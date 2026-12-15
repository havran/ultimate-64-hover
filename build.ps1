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
Invoke-Step python @("gen_craft.py")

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

# landscape measurement (lander.asm): gen_lander.py writes the tables for one grid size
$landers = @(
    @{ name = "lander_v1";     grid = @("12", "10"); defines = @("-D", "CELLS=0") }
    @{ name = "lander_v2";     grid = @("12", "10"); defines = @("-D", "CELLS=1") }
    @{ name = "lander_v1_10x8"; grid = @("10", "8"); defines = @("-D", "CELLS=0") }
    @{ name = "lander_v2_10x8"; grid = @("10", "8"); defines = @("-D", "CELLS=1") }
    # view "d" of ref/lander.py VIEWS: lower camera, 12 rows (grid, then CY and CAMH)
    @{ name = "lander_v2_d";   grid = @("12", "12", "5", "170"); defines = @("-D", "CELLS=1") }
    @{ name = "lander_v1_d";   grid = @("12", "12", "5", "170"); defines = @("-D", "CELLS=0") }
    # view "d" with fog over 4 rows instead of 2 (last argument: fog rows)
    @{ name = "lander_v2_d_fog4"; grid = @("12", "12", "5", "170", "4"); defines = @("-D", "CELLS=1") }
    # view "d", fog over 2 rows, 4 or 5 character rows cut at the bottom (5: the choice)
    @{ name = "lander_v2_d_cut4"; grid = @("12", "12", "5", "170", "2", "4"); defines = @("-D", "CELLS=1") }
    @{ name = "lander_v2_d_cut5"; grid = @("12", "12", "5", "170", "2", "5"); defines = @("-D", "CELLS=1") }
    # the same view flown with the joystick in port 2 (step 3)
    @{ name = "lander_joy";    grid = @("12", "12", "5", "170", "2", "5"); defines = @("-D", "CELLS=1", "-D", "JOY=1") }
    # step 4: the craft in four sprites, with its shadow on the ground
    @{ name = "lander_craft";  grid = @("12", "12", "5", "170", "2", "5"); defines = @("-D", "CELLS=1", "-D", "JOY=1", "-D", "CRAFT=1") }
    # step 5: thrust, gravity, landing on the pad and crashing
    @{ name = "lander_fly";    grid = @("12", "12", "5", "170", "2", "5"); defines = @("-D", "CELLS=1", "-D", "JOY=1", "-D", "CRAFT=1", "-D", "FLY=1") }
    # the same with the sprite multiplexer's test scene: 15 more sprites among the craft's
    @{ name = "lander_fly_mux"; grid = @("12", "12", "5", "170", "2", "5"); defines = @("-D", "CELLS=1", "-D", "JOY=1", "-D", "CRAFT=1", "-D", "FLY=1", "-D", "MUXTEST=1") }
)
foreach ($p in $landers) {
    Invoke-Step python (@("gen_lander.py") + $p.grid)
    $arguments = @("-a", "-q", "lander.asm", "-D", "TILESX=$($p.grid[0])", "-D", "TILESZ=$($p.grid[1])") +
        $p.defines + @("-o", "$($p.name).prg", "-l", "$($p.name).lbl")
    Invoke-Step $asm $arguments
    "{0,-12} {1,6} bytes" -f "$($p.name).prg", (Get-Item "$($p.name).prg").Length
}
