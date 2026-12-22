# Tests of scripts/godot.ps1 on Windows (Windows PowerShell 5.1) against a
# fake `godot` (godot.cmd running a Node script) that logs its arguments.
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tests\godot_ps1_test.ps1
$ErrorActionPreference = 'Continue'
$repo = Split-Path -Parent $PSScriptRoot
$script = Join-Path $repo 'scripts\godot.ps1'
$ps = Join-Path $PSHOME 'powershell.exe'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('godot-ps1-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null

$script:passed = 0
$script:failed = 0
function Pass { $script:passed++ }
function Fail([string]$What) { Write-Output "FAIL: $What"; $script:failed++ }

# The fake: `--version` prints $env:FAKE_GODOT_VERSION, anything else is
# logged to $env:GODOT_LOG (else godot.log next to bin\: a process started
# through WMI doesn't get this one's environment), one argument per `|`.
$node = (Get-Command node -CommandType Application | Select-Object -First 1).Source
$bin = Join-Path $tmp 'bin'
New-Item -ItemType Directory -Path $bin | Out-Null
Set-Content -LiteralPath (Join-Path $bin 'fake-godot.js') -Encoding ASCII -Value @'
const fs = require("fs");
const args = process.argv.slice(2);
if (args[0] === "--version") {
  console.log(process.env.FAKE_GODOT_VERSION || "4.8.stable.official.abc1234");
  process.exit(0);
}
fs.appendFileSync(process.env.GODOT_LOG || require("path").join(__dirname, "..", "godot.log"), args.map((a) => a + "|").join("") + "\n");
'@
Set-Content -LiteralPath (Join-Path $bin 'godot.cmd') -Encoding ASCII -Value "@`"$node`" `"%~dp0fake-godot.js`" %*"

$log = Join-Path $tmp 'godot.log'
$sysPath = "$env:SystemRoot\System32;$env:SystemRoot;$env:SystemRoot\System32\WindowsPowerShell\v1.0"
$home2 = Join-Path $tmp 'home'
New-Item -ItemType Directory -Path $home2 | Out-Null

# Runs the helper with PATH = $Pre + the system folders, APPDATA and
# LOCALAPPDATA in $tmp; sets $script:out and $script:status.
function Run([string]$Pre, [string[]]$Arguments, [hashtable]$Env = @{}) {
    Set-Content -LiteralPath $log -Value $null
    $saved = @{}
    $vars = @{
        PATH = $(if ($Pre) { "$Pre;$sysPath" } else { $sysPath })
        GODOT_LOG = $log
        APPDATA = (Join-Path $home2 'AppData\Roaming')
        LOCALAPPDATA = (Join-Path $home2 'AppData\Local')
        USERPROFILE = $home2
        GODOT_PATH = $null
        FAKE_GODOT_VERSION = $null
    }
    foreach ($k in $Env.Keys) { $vars[$k] = $Env[$k] }
    foreach ($k in $vars.Keys) {
        $saved[$k] = [Environment]::GetEnvironmentVariable($k)
        [Environment]::SetEnvironmentVariable($k, $vars[$k])
    }
    try {
        $script:out = (& $ps -NoProfile -ExecutionPolicy Bypass -File $script @Arguments 2>&1 | Out-String)
        $script:status = $LASTEXITCODE
    } finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    }
}

function ExpectOk([string]$What) { if ($script:status -eq 0) { Pass } else { Fail "${What}: exit $($script:status): $($script:out)" } }
function ExpectFail([string]$What) { if ($script:status -ne 0) { Pass } else { Fail "${What}: should fail: $($script:out)" } }
function ExpectOut([string]$What, [string]$Text) {
    if ($script:out.Contains($Text)) { Pass } else { Fail "${What}: output lacks `"$Text`": $($script:out)" }
}
function ExpectLog([string]$What, [string]$Want) {
    $got = ''
    if (Test-Path -LiteralPath $log) { $got = ([IO.File]::ReadAllText($log)).Trim() }
    if ($got -ceq $Want) { Pass } else { Fail "${What}: godot got `"$got`", want `"$Want`"" }
}

# A Godot project with a main scene and a second scene.
$proj = Join-Path $tmp 'my game'
New-Item -ItemType Directory -Path (Join-Path $proj 'levels') | Out-Null
Set-Content -LiteralPath (Join-Path $proj 'project.godot') -Value @'
config_version=5

[application]

config/name="My Game"
run/main_scene="res://main.tscn"
'@
Set-Content -LiteralPath (Join-Path $proj 'main.tscn') -Value '[gd_scene format=3]'
Set-Content -LiteralPath (Join-Path $proj 'levels\level 2.tscn') -Value '[gd_scene format=3]'

# --- check ---
Run $bin @('check')
ExpectOk 'check finds godot on the PATH'
ExpectOut 'check' 'Godot 4.8.stable.official.abc1234'

Run '' @('check')
ExpectFail 'check without Godot'
ExpectOut 'check without Godot' "isn't installed"

Run $bin @('check') @{ FAKE_GODOT_VERSION = '3.6.stable.official.x' }
ExpectFail 'check with Godot 3 only'
ExpectOut 'check with Godot 3 only' 'needs Godot 4'

Run '' @('check') @{ GODOT_PATH = (Join-Path $bin 'godot.cmd') }
ExpectOk 'check with GODOT_PATH'

Run '' @('path')
ExpectFail 'path without Godot'
Run $bin @('path')
ExpectOut 'path' (Join-Path $bin 'godot.cmd')

# --- open (detached, through WMI) ---
Run $bin @('open', $proj)
ExpectOk 'open'
ExpectOut 'open' "Opening $proj in Godot 4.8"
for ($i = 0; $i -lt 100 -and -not ((Test-Path -LiteralPath $log) -and (Get-Item -LiteralPath $log).Length -gt 2); $i++) {
    Start-Sleep -Milliseconds 100
}
ExpectLog 'open starts the editor' "--path|$proj|--editor|"

Run $bin @('open', $home2)
ExpectFail "open a folder that isn't a Godot project"

# --- play ---
Run $bin @('play', $proj)
ExpectOk 'play the main scene'
ExpectLog 'play the main scene' "--path|$proj|"

Run $bin @('play', $proj, 'levels/level 2.tscn')
ExpectOk 'play a relative scene'
ExpectLog 'play a relative scene' "--path|$proj|res://levels/level 2.tscn|"

Run $bin @('play', $proj, 'res://levels/level 2.tscn')
ExpectOk 'play a res:// scene'
ExpectLog 'play a res:// scene' "--path|$proj|res://levels/level 2.tscn|"

Set-Content -LiteralPath (Join-Path $tmp 'outside.tscn') -Value '[gd_scene format=3]'
foreach ($bad in @('../outside.tscn', 'res://../outside.tscn', 'levels/./level 2.tscn', 'levels//level 2.tscn', 'levels\level 2.tscn', 'main.gd', 'missing.tscn')) {
    Run $bin @('play', $proj, $bad)
    ExpectFail "play refuses scene $bad"
    ExpectLog "play never runs godot for $bad" ''
}

# --- export ---
Run $bin @('export', $proj)
ExpectFail 'export without export_presets.cfg'
ExpectOut 'export without presets' 'No export_presets.cfg'

Set-Content -LiteralPath (Join-Path $proj 'export_presets.cfg') -Value @'
[preset.0]

name="Windows Desktop"
platform="Windows Desktop"
export_path="builds/windows/game.exe"

[preset.0.options]

name="not a preset name"

[preset.1]

name="Linux"
platform="Linux"
export_path=""
'@

Run $bin @('export', $proj)
ExpectFail 'export without export templates'
ExpectOut 'export without templates' 'Manage Export Templates'
ExpectLog 'export without templates never runs godot' ''

New-Item -ItemType Directory -Force -Path (Join-Path $home2 'AppData\Roaming\Godot\export_templates\4.8.stable') | Out-Null
Run $bin @('export', $proj)
ExpectOk 'export the first preset to its export path'
ExpectLog 'export the first preset' "--headless|--path|$proj|--export-release|Windows Desktop|builds/windows/game.exe|"
if (Test-Path -LiteralPath (Join-Path $proj 'builds\windows') -PathType Container) { Pass } else { Fail 'export creates the output folder' }

Run $bin @('export', $proj, 'Linux', 'out/My Game.x86_64')
ExpectOk 'export a named preset'
ExpectLog 'export a named preset' "--headless|--path|$proj|--export-release|Linux|out/My Game.x86_64|"

Run $bin @('export', $proj, 'not a preset name')
ExpectFail 'export an unknown preset'
ExpectOut 'export an unknown preset' 'Presets: Windows Desktop, Linux'

# --- import ---
Run $bin @('import', $proj)
ExpectOk 'import'
ExpectLog 'import' "--headless|--path|$proj|--import|"

Run $bin @('import', $proj) @{ FAKE_GODOT_VERSION = '4.1.3.stable.official.x' }
ExpectFail 'import with Godot 4.1'
ExpectOut 'import with Godot 4.1' '4.2 or newer'

# --- git-setup ---
$gitp = Join-Path $tmp 'gitp'
New-Item -ItemType Directory -Path $gitp | Out-Null
Run '' @('git-setup', $gitp)
ExpectOk 'git-setup'
$want = [IO.File]::ReadAllText((Join-Path $repo 'templates\godot.gitignore'))
if ([IO.File]::ReadAllText((Join-Path $gitp '.gitignore')) -ceq $want) { Pass } else { Fail 'git-setup copies .gitignore' }
Run '' @('git-setup', $gitp)
ExpectOut 'git-setup again adds nothing' '.gitignore: 0 line(s) added'
[IO.File]::WriteAllText((Join-Path $gitp '.gitignore'), "node_modules/`r`n.godot/")
Run '' @('git-setup', $gitp)
$lines = Get-Content -LiteralPath (Join-Path $gitp '.gitignore')
if ($lines -contains 'node_modules/') { Pass } else { Fail "git-setup keeps the user's lines" }
if (@($lines | Where-Object { $_ -eq '.godot/' }).Count -eq 1) { Pass } else { Fail "git-setup doesn't repeat .godot/" }
if ($lines -contains 'export_credentials.cfg') { Pass } else { Fail 'git-setup adds missing lines' }

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Output "$($script:passed) passed, $($script:failed) failed"
if ($script:failed -gt 0) { exit 1 }
exit 0
