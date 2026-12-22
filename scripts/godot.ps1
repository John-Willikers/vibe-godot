# Helper of the Vibe IDE Godot plugin, for Windows (scripts/godot.sh is the
# Linux/macOS one). Written for Windows PowerShell 5.1. It finds Godot 4 and
# drives it.
#
#   godot.ps1 check                      Setup: is Godot 4 installed?
#   godot.ps1 install                    Setup: install it (winget)
#   godot.ps1 path                       The Godot 4 executable it uses
#   godot.ps1 open <project>             Run: open the project in the editor
#   godot.ps1 play <project> [scene]     Run: run the main scene, or <scene>
#   godot.ps1 export <project> [preset] [output]
#                                        Run: export a release build
#   godot.ps1 import <project>           Run: import the assets (fills .godot\)
#   godot.ps1 git-setup <project>        Run: Godot .gitignore and .gitattributes
#
# Godot is looked for in $env:GODOT_PATH, then `godot` and `godot4` on the
# PATH, then the usual install folders (winget's included); the first Godot
# 4.x wins. Output and headless runs use its console twin
# (Godot_v4.x_win64_console.exe, godot_console.exe) when there is one.
param(
    [Parameter(Position = 0)][string]$Command,
    [Parameter(Position = 1)][string]$Project,
    [Parameter(Position = 2)][string]$Arg1 = '',
    [Parameter(Position = 3)][string]$Arg2 = ''
)

# Not 'Stop': Windows PowerShell 5.1 then turns a native command's
# redirected stderr into errors. Exit codes are checked instead.
$ErrorActionPreference = 'Continue'
$PluginDir = Split-Path -Parent $PSScriptRoot

function Fail([string]$Message) {
    [Console]::Error.WriteLine($Message)
    exit 1
}

# Where Godot may be, best first.
function Get-Candidates {
    $list = @()
    if ($env:GODOT_PATH) { $list += $env:GODOT_PATH }
    foreach ($n in @('godot', 'godot4')) {
        foreach ($c in @(Get-Command $n -CommandType Application -ErrorAction SilentlyContinue)) {
            $list += $c.Source
        }
    }
    if ($env:LOCALAPPDATA) {
        $list += Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\godot.exe'
        $pkgs = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
        if (Test-Path -LiteralPath $pkgs) {
            $found = Get-ChildItem -LiteralPath $pkgs -Directory -Filter 'GodotEngine.GodotEngine_*' -ErrorAction SilentlyContinue |
                ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -File -Filter 'Godot_v4*.exe' -ErrorAction SilentlyContinue } |
                Where-Object { $_.Name -notlike '*_console.exe' } |
                Sort-Object Name -Descending
            foreach ($f in @($found)) { $list += $f.FullName }
        }
    }
    foreach ($d in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if ($d) {
            $list += Join-Path $d 'Godot\Godot.exe'
            $list += Join-Path $d 'Godot_4\Godot.exe'
        }
    }
    if ($env:USERPROFILE) { $list += Join-Path $env:USERPROFILE 'Godot\Godot.exe' }
    return $list
}

# The console twin of a Godot executable (prints to the console it runs
# in), or the executable itself when it has none.
function Get-ConsoleExe([string]$Exe) {
    $dir = Split-Path -Parent $Exe
    $base = [IO.Path]::GetFileNameWithoutExtension($Exe)
    $twin = Join-Path $dir ($base + '_console.exe')
    if (Test-Path -LiteralPath $twin -PathType Leaf) { return $twin }
    return $Exe
}

# The version a Godot executable reports (4.8.stable.official.abc1234), or
# $null when it doesn't run.
function Get-GodotVersion([string]$Exe) {
    $out = & (Get-ConsoleExe $Exe) --version 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    foreach ($line in @($out)) {
        $l = "$line".Trim()
        if ($l) { return $l }
    }
    return $null
}

$script:Godot = $null
$script:GodotVersion = $null
$script:Other = $null

# Sets $script:Godot and $script:GodotVersion to the first Godot 4.x found;
# $false (with $script:Other set to a non-4 Godot found, if any) when none.
function Find-Godot {
    foreach ($c in Get-Candidates) {
        if (-not $c -or -not (Test-Path -LiteralPath $c -PathType Leaf)) { continue }
        $v = Get-GodotVersion $c
        if (-not $v) { continue }
        if ($v -like '4.*') {
            $script:Godot = $c
            $script:GodotVersion = $v
            return $true
        }
        if (-not $script:Other) { $script:Other = "$c ($v)" }
    }
    return $false
}

function Assert-Godot {
    if (Find-Godot) { return }
    if ($script:Other) {
        Fail "Found $($script:Other), but the Godot plugin needs Godot 4: install it in Settings > Server setup."
    }
    Fail "Godot 4 isn't installed: install it in Settings > Server setup (Godot plugin), or set GODOT_PATH."
}

function Assert-Project {
    if (-not $Project) { Fail "usage: godot.ps1 $Command <project>" }
    if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot') -PathType Leaf)) {
        Fail "$Project is not a Godot project (no project.godot)."
    }
}

function Invoke-Check {
    if (Find-Godot) {
        Write-Output "Godot $($script:GodotVersion) ($($script:Godot))"
        exit 0
    }
    if ($script:Other) {
        Write-Output "Found $($script:Other), but the plugin needs Godot 4"
    } else {
        Write-Output "Godot 4 isn't installed"
    }
    exit 1
}

function Invoke-Install {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Fail 'Installing Godot needs winget (App Installer, from the Microsoft Store), or install it from https://godotengine.org/download and set GODOT_PATH.'
    }
    & winget install --id GodotEngine.GodotEngine --exact --source winget --accept-package-agreements --accept-source-agreements
    exit $LASTEXITCODE
}

function Invoke-Path {
    Assert-Godot
    Write-Output $script:Godot
    exit 0
}

function Invoke-Open {
    Assert-Project
    Assert-Godot
    Write-Output "Opening $Project in Godot $($script:GodotVersion)"
    # Start the editor on its own, outside this run: the next run (Play,
    # Export...) stops this one and everything in its Job Object. A process
    # created through WMI (Win32_Process.Create) isn't in the job.
    try {
        $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
            CommandLine      = "`"$($script:Godot)`" --path `"$Project`" --editor"
            CurrentDirectory = $Project
        }
        if ($r.ReturnValue -eq 0) {
            Write-Output 'The editor is starting.'
            exit 0
        }
        Write-Output "(couldn't start it through WMI: error $($r.ReturnValue))"
    } catch {
        Write-Output "(couldn't start it through WMI: $($_.Exception.Message))"
    }
    Write-Output '(starting it as part of this run: the next run closes the editor)'
    Set-Location -LiteralPath $Project
    & $script:Godot --path $Project --editor
    exit $LASTEXITCODE
}

# The res:// path of $Scene (res://a/b.tscn or a/b.tscn), or fails: it
# must end in .tscn or .scn, use /, fit on one line, have no '..', '.' or
# empty parts, and exist in the project.
function Get-ScenePath([string]$Scene) {
    $rel = $Scene
    if ($rel.StartsWith('res://')) { $rel = $rel.Substring(6) }
    if (-not ($rel -like '*.tscn' -or $rel -like '*.scn')) {
        Fail "The scene must be a .tscn or .scn path like res://levels/level_1.tscn (got: $Scene)."
    }
    if ($rel.Contains('\') -or $rel.Contains("`n") -or $rel.Contains("`r")) {
        Fail "The scene path must use / and fit on one line (got: $Scene)."
    }
    foreach ($part in $rel.Split('/')) {
        if ($part -eq '' -or $part -eq '.' -or $part -eq '..') {
            Fail "The scene path must be inside the project, with no '..', '.' or empty parts (got: $Scene)."
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Project $rel) -PathType Leaf)) {
        Fail "No scene $Scene in $Project."
    }
    return "res://$rel"
}

function Invoke-Play {
    Assert-Project
    $scene = $Arg1
    if ($scene) {
        $scene = Get-ScenePath $scene
    } elseif (-not (Select-String -LiteralPath (Join-Path $Project 'project.godot') -Pattern '^run/main_scene=' -Quiet)) {
        Fail 'The project has no main scene: set one in Project > Project Settings > Application > Run, or give the target a scene.'
    }
    Assert-Godot
    $what = 'the main scene'
    if ($scene) { $what = $scene }
    Write-Output "Running $what with Godot $($script:GodotVersion)"
    Set-Location -LiteralPath $Project
    $exe = Get-ConsoleExe $script:Godot
    if ($scene) { & $exe --path $Project $scene } else { & $exe --path $Project }
    exit $LASTEXITCODE
}

# @{ Name; Path } per preset of export_presets.cfg, in order.
function Get-Presets([string]$Cfg) {
    $list = @()
    $inPreset = $false
    $cur = $null
    foreach ($line in Get-Content -LiteralPath $Cfg) {
        $l = $line.TrimEnd()
        if ($l.StartsWith('[')) {
            $inPreset = $l -match '^\[preset\.[0-9]+\]$'
            if ($inPreset) {
                $cur = [pscustomobject]@{ Name = ''; Path = '' }
                $list += $cur
            }
            continue
        }
        if (-not $inPreset) { continue }
        if ($l -match '^name="(.*)"$') { $cur.Name = $Matches[1] }
        elseif ($l -match '^export_path="(.*)"$') { $cur.Path = $Matches[1] }
    }
    return $list
}

# Where the export templates of Godot version $Version go: next to Godot
# when it is self-contained, else %APPDATA%\Godot.
function Get-TemplatesDir([string]$Version) {
    $tv = $Version
    if ($Version -match '^([0-9][0-9.]*\.[a-z][a-z0-9]*)\.') { $tv = $Matches[1] }
    if ($Version -like '*.mono.*') { $tv = "$tv.mono" }
    $dir = Split-Path -Parent $script:Godot
    if ((Test-Path -LiteralPath (Join-Path $dir '._sc_')) -or (Test-Path -LiteralPath (Join-Path $dir '_sc_'))) {
        return Join-Path $dir "editor_data\export_templates\$tv"
    }
    return Join-Path $env:APPDATA "Godot\export_templates\$tv"
}

function Invoke-Export {
    Assert-Project
    $preset = $Arg1
    $out = $Arg2
    $cfg = Join-Path $Project 'export_presets.cfg'
    if (-not (Test-Path -LiteralPath $cfg -PathType Leaf)) {
        Fail 'No export_presets.cfg: add an export preset in the editor (Project > Export), then commit export_presets.cfg.'
    }
    $presets = @(Get-Presets $cfg)
    if ($presets.Count -eq 0) { Fail 'export_presets.cfg has no presets: add one in the editor (Project > Export).' }
    if (-not $preset) { $preset = $presets[0].Name }
    $p = $presets | Where-Object { $_.Name -ceq $preset } | Select-Object -First 1
    if (-not $p) {
        Fail ("No export preset `"$preset`" in export_presets.cfg. Presets: " + (($presets | ForEach-Object { $_.Name }) -join ', '))
    }
    if (-not $out) {
        $out = $p.Path
        if (-not $out) { Fail "Preset `"$preset`" has no export path: set one in the editor, or give the target an output." }
    }
    if ($out.StartsWith('-')) { Fail "The output must be a file path (got: $out)." }
    if ($out.Contains("`n") -or $out.Contains("`r")) { Fail 'The output must fit on one line.' }
    Assert-Godot
    $t = Get-TemplatesDir $script:GodotVersion
    if (-not (Test-Path -LiteralPath $t -PathType Container)) {
        Fail "No export templates for Godot $($script:GodotVersion) (looked in $t): install them in the editor (Editor > Manage Export Templates), then run this again."
    }
    # Godot needs the output's folder to exist; a relative output is in the project.
    $full = $out
    if (-not [IO.Path]::IsPathRooted($out)) { $full = Join-Path $Project $out }
    $dir = Split-Path -Parent $full
    if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    Write-Output "Exporting `"$preset`" to $out"
    Set-Location -LiteralPath $Project
    & (Get-ConsoleExe $script:Godot) --headless --path $Project --export-release $preset $out
    exit $LASTEXITCODE
}

function Invoke-Import {
    Assert-Project
    Assert-Godot
    if ($script:GodotVersion -like '4.0.*' -or $script:GodotVersion -like '4.1.*') {
        Fail "Importing from the command line needs Godot 4.2 or newer (this is $($script:GodotVersion)): open the editor instead."
    }
    Write-Output "Importing $Project with Godot $($script:GodotVersion)"
    Set-Location -LiteralPath $Project
    & (Get-ConsoleExe $script:Godot) --headless --path $Project --import
    exit $LASTEXITCODE
}

# Append the lines of template $Template missing from $Dest (blank lines
# and comments aside), or copy it when $Dest doesn't exist.
function Merge-Lines([string]$Template, [string]$Dest) {
    $name = Split-Path -Leaf $Dest
    if (-not (Test-Path -LiteralPath $Dest)) {
        Copy-Item -LiteralPath $Template -Destination $Dest
        Write-Output "Created $name"
        return
    }
    $have = @{}
    foreach ($l in Get-Content -LiteralPath $Dest) { $have[$l.TrimEnd()] = $true }
    $missing = @()
    foreach ($l in Get-Content -LiteralPath $Template) {
        $t = $l.TrimEnd()
        if (-not $t -or $t.StartsWith('#')) { continue }
        if (-not $have.ContainsKey($t)) { $missing += $t }
    }
    if ($missing.Count -gt 0) {
        $text = [IO.File]::ReadAllText($Dest)
        $nl = "`n"
        if ($text.Contains("`r`n")) { $nl = "`r`n" }
        $add = ''
        if ($text.Length -gt 0 -and -not $text.EndsWith("`n")) { $add += $nl }
        $add += $nl + '# Added by the Vibe IDE Godot plugin' + $nl + ($missing -join $nl) + $nl
        [IO.File]::AppendAllText($Dest, $add)
    }
    Write-Output "${name}: $($missing.Count) line(s) added"
}

function Invoke-GitSetup {
    if (-not $Project) { Fail 'usage: godot.ps1 git-setup <project>' }
    if (-not (Test-Path -LiteralPath $Project -PathType Container)) { Fail "No folder $Project" }
    Set-Location -LiteralPath $Project
    Merge-Lines (Join-Path $PluginDir 'templates\godot.gitignore') (Join-Path $Project '.gitignore')
    Merge-Lines (Join-Path $PluginDir 'templates\godot.gitattributes') (Join-Path $Project '.gitattributes')
    $lfs = $false
    if (Get-Command git -ErrorAction SilentlyContinue) {
        & git lfs version *> $null
        $lfs = ($LASTEXITCODE -eq 0)
    }
    if ($lfs) {
        & git lfs install --local *> $null
        if ($LASTEXITCODE -eq 0) { Write-Output 'Git LFS is on for this repository.' }
    } else {
        Write-Output "Git LFS isn't installed: install it in Settings > Server setup, then run this again."
    }
    Write-Output 'Review and commit .gitignore and .gitattributes. Files committed before'
    Write-Output 'keep their old form; moving them to LFS rewrites history (git lfs migrate).'
    exit 0
}

switch ($Command) {
    'check' { Invoke-Check }
    'install' { Invoke-Install }
    'path' { Invoke-Path }
    'open' { Invoke-Open }
    'play' { Invoke-Play }
    'export' { Invoke-Export }
    'import' { Invoke-Import }
    'git-setup' { Invoke-GitSetup }
    default { Fail 'usage: godot.ps1 check|install|path|open <project>|play <project> [scene]|export <project> [preset] [output]|import <project>|git-setup <project>' }
}
