# Upload a PRG (default ship.prg) to a Commodore 64 Ultimate, run it and measure frames per
# second, first synced to the display and then free running (same as pressing SPACE).
# The program selects the fastest CPU speed itself through $D031. For that this script
# switches "Turbo Control" to "U64 Turbo Registers" (current setting only, not saved to
# flash). Use -KeepSettings to leave the machine's settings alone.
# The network password comes from the environment variable ULTIMATE_PASSWORD, or from a line
# ULTIMATE_PASSWORD=... in the file -EnvFile (default: .env next to this script, then the
# development folder below). If neither has it, it is asked for (masked). Never stored by this script.
# The output is also written to build\ultimate_<program>.txt.
param(
    [string]$Ip = "192.168.1.228",
    [string]$Prg = (Join-Path $PSScriptRoot "ship.prg"),
    [int]$Seconds = 10,
    [switch]$NoPassword,
    [string]$EnvFile = "",
    [switch]$KeepSettings,
    [switch]$SkipBoot       # lander_fly: press the start screen's "go" for you (b_go in the .lbl)
)
$ErrorActionPreference = "Stop"
$base = "http://$Ip/v1"
New-Item -ItemType Directory -Force (Join-Path $PSScriptRoot "build") | Out-Null
$log = Join-Path $PSScriptRoot ("build\ultimate_{0}.txt" -f [IO.Path]::GetFileNameWithoutExtension($Prg))
Set-Content $log "run $(Get-Date -Format s) against $Ip"

function Write-Log([string]$text) {
    Write-Host $text
    Add-Content $log $text
}

$headers = @{}
if (-not $NoPassword) {
    $password = $env:ULTIMATE_PASSWORD
    $candidates = if ($EnvFile) { @($EnvFile) } else {
        @((Join-Path $PSScriptRoot ".env"), "e:\Retro Gaming\_commodore64_\_ultimate_64_development_\.env")
    }
    foreach ($file in $candidates) {
        if ($password -or -not (Test-Path -LiteralPath $file)) { continue }
        foreach ($line in Get-Content -LiteralPath $file) {
            if ($line -match '^\s*ULTIMATE_PASSWORD\s*=\s*(.*?)\s*$') {
                $password = $Matches[1].Trim('"', "'")
                Write-Host "password read from $file"
                break
            }
        }
    }
    if (-not $password) {
        $password = Read-Host "Ultimate network password (Enter if none)" -MaskInput
    }
    if ($password) { $headers["X-Password"] = $password }
}

function Invoke-Api([string]$path) {
    Invoke-RestMethod "$base/$path" -Headers $headers -TimeoutSec 10
}

# one byte of C64 memory through DMA
function Get-Byte([string]$address) {
    $r = Invoke-WebRequest "$base/machine:readmem?address=$address&length=1" -Headers $headers -TimeoutSec 10
    $r.RawContentStream.ToArray()[0]
}

try {
    Write-Log ("info: " + (Invoke-Api "info" | ConvertTo-Json -Compress))
    $turboPath = $null
    foreach ($category in (Invoke-Api "configs").categories | Where-Object { $_ -match "U64|C64" }) {
        $settings = Invoke-Api ("configs/" + [uri]::EscapeDataString($category))
        Write-Log ("config: " + ($settings | ConvertTo-Json -Compress -Depth 5))
        foreach ($item in $settings.$category.PSObject.Properties) {
            if ($item.Name -match "^turbo\s*control$") {
                $turboPath = "configs/" + [uri]::EscapeDataString($category) + "/" + [uri]::EscapeDataString($item.Name)
                $turboValue = $item.Value
            }
        }
    }

    if (-not $turboPath) {
        Write-Log "warning: no 'Turbo Control' setting found, turbo may stay off"
    }
    elseif ($turboValue -in "U64 Turbo Registers", "TurboEnable Bit") {
        Write-Log "turbo control: already '$turboValue'"
    }
    elseif ($KeepSettings) {
        Write-Log "turbo control: '$turboValue' left unchanged, the program cannot set the speed"
    }
    else {
        Write-Log ("turbo setting: " + (Invoke-Api $turboPath | ConvertTo-Json -Compress -Depth 5))
        $value = [uri]::EscapeDataString("U64 Turbo Registers")
        $reply = Invoke-RestMethod "$base/${turboPath}?value=$value" -Method Put -Headers $headers -TimeoutSec 10
        Write-Log ("turbo control: '$turboValue' -> 'U64 Turbo Registers' " + ($reply | ConvertTo-Json -Compress))
    }

    $reply = Invoke-RestMethod "$base/runners:run_prg" -Method Post -Headers $headers -InFile $Prg `
        -ContentType "application/octet-stream" -TimeoutSec 30
    Write-Log ("run_prg: " + ($reply | ConvertTo-Json -Compress))
    if ($SkipBoot) {
        # the start screen waits for SPACE, the joystick or fire; b_go = 1 ends it from outside
        $labels = [IO.Path]::ChangeExtension($Prg, ".lbl")
        $line = if (Test-Path -LiteralPath $labels) { Select-String -LiteralPath $labels -Pattern '^b_go\s*=\s*\$([0-9a-fA-F]+)' | Select-Object -First 1 }
        if ($line) {
            Start-Sleep -Seconds 1.5    # after the start screen has cleared it
            $null = Invoke-RestMethod ("$base/machine:writemem?address={0}&data=01" -f $line.Matches[0].Groups[1].Value) -Method Put -Headers $headers -TimeoutSec 10
            Write-Log "start screen skipped (b_go)"
        }
        else { Write-Log "no b_go in $labels, nothing to skip" }
    }
    Start-Sleep -Seconds 5      # reset, DMA load and RUN
    Write-Log ('$D031 reads ${0:X2}' -f (Get-Byte "D031"))

    # framecnt at $0003 counts rendered frames modulo 256
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $last = Get-Byte "0003"
    $started = $clock.Elapsed.TotalSeconds
    $frames = 0
    do {
        Start-Sleep -Milliseconds 500
        $now = Get-Byte "0003"
        $elapsed = $clock.Elapsed.TotalSeconds - $started
        $frames += ($now - $last + 256) % 256
        $last = $now
    } while ($elapsed -lt $Seconds)
    Write-Log ("measured: {0} frames in {1:n2} s = {2:n1} frames per second" -f $frames, $elapsed, ($frames / $elapsed))
    function Get-Counter { (Get-Byte "003D") + 256 * (Get-Byte "003E") }
    Write-Log ("on screen counter, synced: {0}" -f (Get-Counter))

    # same as pressing SPACE: do not wait for the display, count for a few seconds
    function Set-Byte([string]$address, [string]$value) {
        $null = Invoke-RestMethod "$base/machine:writemem?address=$address&data=$value" -Method Put -Headers $headers -TimeoutSec 10
    }
    Set-Byte "0078" "01"
    Start-Sleep -Seconds 3
    $samples = foreach ($i in 1..5) { Get-Counter; Start-Sleep -Seconds 1 }
    Write-Log ("on screen counter, no sync: {0}" -f ($samples -join ", "))
    Set-Byte "0078" "00"
}
catch {
    Write-Log "error: $($_.Exception.Message)"
    exit 1
}
