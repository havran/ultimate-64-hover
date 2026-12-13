# Build every program: run the generators, then assemble. Needs Python 3.8+ and
# 64tass (in tools\64tass\ or on the PATH).
#   pwsh -File build.ps1
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$asm = Join-Path $PSScriptRoot "tools\64tass\64tass.exe"
if (-not (Test-Path $asm)) { $asm = (Get-Command 64tass -ErrorAction Stop).Source }

function Invoke-Step([string]$exe, [string[]]$arguments) {
    & $exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "$exe $arguments failed ($LASTEXITCODE)" }
}

Invoke-Step python @("gen_data.py")
Invoke-Step python @("gen_ship.py")

$programs = @(
    @{ name = "cube";   source = "main.asm"; defines = @() }
    @{ name = "ship";   source = "ship.asm"; defines = @() }
    @{ name = "ship5";  source = "ship.asm"; defines = @("-D", "NOBJ=5") }
    @{ name = "ship8";  source = "ship.asm"; defines = @("-D", "NOBJ=8") }
    @{ name = "viewer"; source = "ship.asm"; defines = @("-D", "VIEWER=1") }
)
foreach ($p in $programs) {
    $arguments = @("-a", "-q", $p.source) + $p.defines + @("-o", "$($p.name).prg", "-l", "$($p.name).lbl")
    Invoke-Step $asm $arguments
    "{0,-12} {1,6} bytes" -f "$($p.name).prg", (Get-Item "$($p.name).prg").Length
}
