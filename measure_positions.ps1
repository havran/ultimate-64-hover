# Measure the free running frame rate of lander_fly.prg on a Commodore 64 Ultimate at chosen
# camera positions. For every position in the JSON file the craft state is poked again and
# again (position, zero velocity, height, flying) while the frames are counted, so the craft
# hangs there although gravity pulls it down. The program must be running (run_ultimate.ps1
# -SkipBoot does that); this script sets the free running flag ($78) and clears it at the end.
#
#   pwsh -File measure_positions.ps1 -Positions build\positions.json
#
# positions.json: [{"name": "...", "x": <24 bit>, "z": <24 bit>, "alt": 175}, ...]
# x and z as in ref/lander_fly.py: camera tile 8.8 << 8 | fraction byte.
# The password is read like in run_ultimate.ps1 (ULTIMATE_PASSWORD, or .env), never printed.
param(
    [string]$Ip = "192.168.1.228",
    [string]$Positions = (Join-Path $PSScriptRoot "build\positions.json"),
    [string]$Prg = (Join-Path $PSScriptRoot "lander_fly.prg"),
    [double]$Seconds = 4
)
$ErrorActionPreference = "Stop"
$base = "http://$Ip/v1"
$headers = @{}
$password = $env:ULTIMATE_PASSWORD
foreach ($file in @((Join-Path $PSScriptRoot ".env"), "e:\Retro Gaming\_commodore64_\_ultimate_64_development_\.env")) {
    if ($password -or -not (Test-Path -LiteralPath $file)) { continue }
    foreach ($line in Get-Content -LiteralPath $file) {
        if ($line -match '^\s*ULTIMATE_PASSWORD\s*=\s*(.*?)\s*$') { $password = $Matches[1].Trim('"', "'"); break }
    }
}
if ($password) { $headers["X-Password"] = $password }

# label addresses from the assembler's label file
$labels = [IO.Path]::ChangeExtension($Prg, ".lbl")
function Get-Label([string]$name) {
    $pattern = '^' + [regex]::Escape($name) + '\s*=\s*\$([0-9a-fA-F]+)'
    $m = Select-String -LiteralPath $labels -Pattern $pattern | Select-Object -First 1
    if (-not $m) { throw "label $name not in $labels" }
    $m.Matches[0].Groups[1].Value
}
$aCamx = Get-Label "camx"; $aVx = Get-Label "f_vx"
function Put([string]$address, [byte[]]$bytes) {
    $hex = ($bytes | ForEach-Object { $_.ToString("X2") }) -join ""
    $null = Invoke-RestMethod "$base/machine:writemem?address=$address&data=$hex" -Method Put -Headers $headers -TimeoutSec 10
}
function Get-Byte([string]$address) {
    $r = Invoke-WebRequest "$base/machine:readmem?address=$address&length=1" -Headers $headers -TimeoutSec 10
    $r.RawContentStream.ToArray()[0]
}
function Poke-State($p) {
    $x = [int64]$p.x; $z = [int64]$p.z; $alt = [int]$p.alt * 256
    Put $aCamx ([byte[]]@((($x -shr 8) -band 255), (($x -shr 16) -band 255), (($z -shr 8) -band 255), (($z -shr 16) -band 255)))
    # f_vx, f_vz, f_vy (0), f_alt, f_xfrac, f_zfrac, f_mode = flying (0), f_timer
    Put $aVx ([byte[]]@(0, 0, 0, 0, 0, 0, ($alt -band 255), (($alt -shr 8) -band 255), ($x -band 255), ($z -band 255), 0, 0))
}

Put "0078" ([byte[]]@(1))              # free running
$out = @()
try {
    foreach ($p in (Get-Content -Raw -LiteralPath $Positions | ConvertFrom-Json)) {
        $until = [Diagnostics.Stopwatch]::StartNew()
        while ($until.Elapsed.TotalSeconds -lt 0.7) { Poke-State $p }       # let the frame settle
        $last = Get-Byte "0003"; $frames = 0
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while ($clock.Elapsed.TotalSeconds -lt $Seconds) {
            Poke-State $p
            $now = Get-Byte "0003"
            $frames += ($now - $last + 256) % 256
            $last = $now
        }
        $fps = $frames / $clock.Elapsed.TotalSeconds
        $line = "{0,-28} {1,6:n1} frames/s" -f $p.name, $fps
        Write-Host $line
        $out += $line
    }
}
finally {
    Put "0078" ([byte[]]@(0))
}
Set-Content (Join-Path $PSScriptRoot "build\measure_positions.txt") $out
