<#
.SYNOPSIS
  Installs pcb_ai (AI design assistant for Altium Designer) on this PC.

.DESCRIPTION
  One run does everything a user would otherwise do by hand:
    1. checks for Altium Designer, Git and Claude Code (offers to install
       Git and the Claude Code CLI when they are missing)
    2. installs the pcb_ai plugin into Claude Code (CLI and the VS Code
       extension share it), then its Python libraries with pip from the
       wheels the plugin carries (runtime\libraries-<n>.zip, pinned and
       hash-checked by runtime\requirements.txt; no PyPI access needed)
       into %LOCALAPPDATA%\pcb_ai\packages
    3. registers the same plugin folder for GitHub Copilot Chat in VS Code
    4. removes an older eda-agent / Altium skill set-up that would fight
       pcb_ai for Altium (everything removed is listed in
       %USERPROFILE%\pcb_ai\old-setup-removed.json)
    5. prepares %USERPROFILE%\pcb_ai and the Altium bridge scripts
    6. puts a "Start pcb_ai in Altium" shortcut on the desktop
    7. offers to start the bridge in a running Altium, then runs the check

  Nothing has to be registered inside Altium.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Install-pcb_ai.ps1

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Install-pcb_ai.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [switch]$NoCopilot,   # do not register the plugin for GitHub Copilot
    [switch]$KeepOld,     # leave an older eda-agent set-up registered
    [switch]$NoShortcut,  # no desktop shortcut
    [switch]$Yes,         # answer yes to every question
    [switch]$Uninstall,   # remove pcb_ai (your data folder stays)
    [string]$Wheelhouse,  # install the libraries from this folder of wheels instead
    [switch]$NoPause,     # close at the end without waiting for Enter
    [string]$Source = 'https://github.com/Aka8sh3/pcb_ai-plugin.git'  # marketplace to install from
)

$ErrorActionPreference = 'Stop'
$Repo = $Source
$PluginId = 'pcb_ai@pcb_ai'
$ShortcutName = 'Start pcb_ai in Altium.lnk'

function Step($m) { Write-Host ""; Write-Host "== $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "  [ok]   $m" -ForegroundColor Green }
function Warn($m) { Write-Host "  [!]    $m" -ForegroundColor Yellow }
function Wait-Close {
    # Keep the window open so the result can be read. Not with -NoPause, and
    # not when nobody can press a key (input redirected: run by a script).
    if ($NoPause) { return }
    try { if ([Console]::IsInputRedirected) { return } } catch { return }
    Write-Host ""
    try { [void](Read-Host "Press Enter to close") } catch { }
}
function Stop-Install($m) {
    Write-Host "  [FAIL] $m" -ForegroundColor Red
    Wait-Close
    exit 1
}
# Any error nobody handled: say it and keep the window open too.
trap {
    Write-Host "  [FAIL] $($_.Exception.Message)" -ForegroundColor Red
    Wait-Close
    exit 1
}
function Ask($question) {
    if ($Yes) { return $true }
    # Without a console to answer (a script or -NonInteractive run), the
    # answer is no: nothing is installed or started that nobody agreed to.
    try { $a = Read-Host "  $question [Y/n]" } catch { return $false }
    if ($null -eq $a) { return $false }
    return ($a -eq '' -or $a -match '^[yYjJ]')
}
function Refresh-Path {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Find-Claude {
    $cmd = Get-Command claude -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $local = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
    if (Test-Path $local) { return $local }
    # The Claude Code extension for VS Code brings its own copy of the CLI.
    $ext = Join-Path $env:USERPROFILE '.vscode\extensions'
    $found = Get-ChildItem $ext -Directory -Filter 'anthropic.claude-code-*' -ErrorAction SilentlyContinue |
        Sort-Object { [version](($_.Name -split '-')[2]) } -Descending |
        ForEach-Object { Join-Path $_.FullName 'resources\native-binary\claude.exe' } |
        Where-Object { Test-Path $_ } | Select-Object -First 1
    return $found
}

function Find-Altium {
    $roots = @("$env:ProgramFiles\Altium", "${env:ProgramFiles(x86)}\Altium") | Where-Object { $_ -and (Test-Path $_) }
    foreach ($r in $roots) {
        $x2 = Get-ChildItem $r -Filter 'X2.EXE' -Recurse -Depth 2 -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($x2) { return $x2.FullName }
    }
    return $null
}

function Invoke-Claude([string[]]$ClaudeArgs) {
    # Windows PowerShell turns a native program's stderr into errors when it
    # is captured; with 'Stop' the first progress line would end the script.
    $ErrorActionPreference = 'Continue'
    $out = & $script:Claude @ClaudeArgs 2>&1 | ForEach-Object { "$_" } | Out-String
    return @{ Code = $LASTEXITCODE; Text = $out.Trim() }
}

$ClaudeDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.claude' }
$PluginDir = Join-Path $ClaudeDir 'plugins\marketplaces\pcb_ai'
$DataHome = if ($env:PCB_AI_HOME) { $env:PCB_AI_HOME } else { Join-Path $env:USERPROFILE 'pcb_ai' }
$Desktop = [Environment]::GetFolderPath('Desktop')

function Find-Runtime {
    # The version Claude Code has installed (installed_plugins.json), so
    # setup registers that folder for Copilot. Never the marketplace copy:
    # VS Code watching it blocks Claude Code's marketplace updates.
    $record = Join-Path $ClaudeDir 'plugins\installed_plugins.json'
    if (Test-Path $record) {
        $entries = (Get-Content $record -Raw | ConvertFrom-Json).plugins.$PluginId
        foreach ($e in @($entries)) {
            if ($e -and $e.installPath) {
                $py = Join-Path $e.installPath 'runtime\python.exe'
                if (Test-Path $py) { return $py }
            }
        }
    }
    return Get-ChildItem (Join-Path $ClaudeDir 'plugins\cache\pcb_ai\pcb_ai') -Directory -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        ForEach-Object { Join-Path $_.FullName 'runtime\python.exe' } |
        Where-Object { Test-Path $_ } | Select-Object -First 1
}

# Author banner, shown prominently when the installer opens.
$bw = 62
function Center($s) {
    $pad = [math]::Max(0, $bw - $s.Length)
    $l = [int]($pad / 2)
    (' ' * $l) + $s + (' ' * ($pad - $l))
}
Write-Host ""
Write-Host ("  +" + ("-" * $bw) + "+") -ForegroundColor DarkCyan
Write-Host ("  |" + (Center "") + "|") -ForegroundColor DarkCyan
Write-Host ("  |" + (Center "V I S H A L   V I J A Y A N   N A I R") + "|") -ForegroundColor Cyan
Write-Host ("  |" + (Center "EME-PE / EMT2") + "|") -ForegroundColor Yellow
Write-Host ("  |" + (Center "") + "|") -ForegroundColor DarkCyan
Write-Host ("  |" + (Center "pcb_ai  -  AI design assistant for Altium Designer") + "|") -ForegroundColor Gray
Write-Host ("  |" + (Center "") + "|") -ForegroundColor DarkCyan
Write-Host ("  +" + ("-" * $bw) + "+") -ForegroundColor DarkCyan
Write-Host ""
Write-Host "pcb_ai installer" -ForegroundColor White

# ---------------------------------------------------------------- uninstall
if ($Uninstall) {
    $script:Claude = Find-Claude
    Step 'Removing pcb_ai'
    $Python = Find-Runtime
    if ($Python) {
        # Unregisters Copilot and anything pcb_ai 1.0 registered.
        & $Python -I -m pcb_ai remove
    }
    if ($script:Claude) {
        $r = Invoke-Claude @('plugin', 'uninstall', $PluginId)
        if ($r.Code -eq 0) { Ok 'Claude Code: plugin uninstalled' } else { Warn $r.Text }
        $r = Invoke-Claude @('plugin', 'marketplace', 'remove', 'pcb_ai')
        if ($r.Code -eq 0) { Ok 'Claude Code: marketplace removed' }
    } else {
        Warn 'Claude Code CLI not found: in Claude Code run /plugin uninstall pcb_ai@pcb_ai'
    }
    $lnk = Join-Path $Desktop $ShortcutName
    if (Test-Path $lnk) { Remove-Item $lnk -Force; Ok 'desktop shortcut removed' }
    # The installed libraries and the unpacked code are caches that the next
    # install re-creates.
    $libs = Join-Path $env:LOCALAPPDATA 'pcb_ai\packages'
    if (Test-Path $libs) { Remove-Item $libs -Recurse -Force; Ok "Python libraries removed ($libs)" }
    $code = Join-Path $env:LOCALAPPDATA 'pcb_ai\code'
    if (Test-Path $code) { Remove-Item $code -Recurse -Force -ErrorAction SilentlyContinue; Ok "unpacked code removed ($code)" }
    Write-Host ""
    Write-Host "Done. Your data stays in $DataHome (delete it by hand if you want)."
    Write-Host "Restart VS Code / Claude Code."
    Wait-Close
    exit 0
}

# ---------------------------------------------------------------- 1. checks
Step 'Checking this PC'
if ($env:OS -ne 'Windows_NT') { Stop-Install 'pcb_ai runs on Windows (where Altium Designer runs).' }
$Altium = Find-Altium
if ($Altium) { Ok "Altium Designer: $Altium" }
else { Warn 'Altium Designer not found under Program Files. pcb_ai installs anyway; it needs Altium to design.' }

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Warn 'Git is missing. Claude Code uses it to download the plugin.'
    if ((Get-Command winget -ErrorAction SilentlyContinue) -and (Ask 'Install Git for Windows now with winget?')) {
        winget install --id Git.Git -e --source winget --accept-package-agreements --accept-source-agreements
        Refresh-Path
    }
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        Stop-Install 'Install Git for Windows (https://git-scm.com/download/win), then run this again.'
    }
}
Ok 'Git'

$script:Claude = Find-Claude
if (-not $script:Claude) {
    Warn 'Claude Code is missing (neither the CLI nor the VS Code extension).'
    if (Ask 'Install the Claude Code CLI now (official installer from claude.ai)?') {
        Invoke-RestMethod https://claude.ai/install.ps1 | Invoke-Expression
        Refresh-Path
        $script:Claude = Find-Claude
    }
    if (-not $script:Claude) {
        Stop-Install 'Install Claude Code (the VS Code extension "Claude Code", or https://claude.ai/code), then run this again.'
    }
}
Ok "Claude Code: $script:Claude"

$VsUser = Join-Path $env:APPDATA 'Code\User'
$HasVsCode = Test-Path $VsUser
$Copilot = $HasVsCode -and -not $NoCopilot

# ---------------------------------------------------------------- Boardwright
# pcb_ai was called Boardwright up to 1.1.0rc9. Its plugin would start a
# second server on the same Altium, so it goes. Its data folder
# (%USERPROFILE%\Boardwright) stays; pcb_ai copies the verified parts, fab
# profiles and run reports from it once.
$OldId = 'boardwright@boardwright'
$OldRecord = Join-Path $ClaudeDir 'plugins\installed_plugins.json'
$OldEntries = if (Test-Path $OldRecord) { @((Get-Content $OldRecord -Raw | ConvertFrom-Json).plugins.$OldId) | Where-Object { $_ } } else { @() }
$OldMarket = Join-Path $ClaudeDir 'plugins\marketplaces\boardwright'
if ($OldEntries -or (Test-Path $OldMarket)) {
    Step 'Removing Boardwright (the old name of pcb_ai)'
    foreach ($e in $OldEntries) {
        $oldPy = Join-Path $e.installPath 'runtime\python.exe'
        if (Test-Path $oldPy) {
            # Unregisters its Copilot folder; its data stays.
            & $oldPy -I -m boardwright remove | Out-Null
            break
        }
    }
    if ($OldEntries) {
        $r = Invoke-Claude @('plugin', 'uninstall', $OldId)
        if ($r.Code -eq 0) { Ok 'Boardwright plugin uninstalled' } else { Warn $r.Text }
    }
    $r = Invoke-Claude @('plugin', 'marketplace', 'remove', 'boardwright')
    if ($r.Code -eq 0) { Ok 'Boardwright marketplace removed' }
    $oldLnk = Join-Path $Desktop 'Start Boardwright in Altium.lnk'
    if (Test-Path $oldLnk) { Remove-Item $oldLnk -Force; Ok 'old desktop shortcut removed' }
    $oldLibs = Join-Path $env:LOCALAPPDATA 'Boardwright'
    if (Test-Path $oldLibs) { Remove-Item $oldLibs -Recurse -Force -ErrorAction SilentlyContinue; Ok "old Python libraries removed ($oldLibs)" }
    Ok "your Boardwright data stays in $(Join-Path $env:USERPROFILE 'Boardwright'); pcb_ai copies it over"
}

# ---------------------------------------------------------------- moved repo
# A PC that installed pcb_ai from another address (the repository moved)
# would keep updating from the old one, so it is moved to $Source: the
# plugin and its marketplace are removed and added again below. The data
# folder and the installed libraries stay.
function Get-SourceKey($s) {
    if (-not $s) { return '' }
    $s = "$s".Trim().TrimEnd('/', '\')
    if ($s -match '\.git$') { $s = $s.Substring(0, $s.Length - 4) }
    return $s.ToLowerInvariant()
}
$Known = Join-Path $ClaudeDir 'plugins\known_marketplaces.json'
$Was = $null
if (Test-Path $Known) {
    try {
        $src = (Get-Content $Known -Raw | ConvertFrom-Json).pcb_ai.source
        if ($src.url) { $Was = $src.url }
        elseif ($src.repo) { $Was = "https://github.com/$($src.repo)" }
        elseif ($src.path) { $Was = $src.path }
    } catch { $Was = $null }
}
if ($Was -and ((Get-SourceKey $Was) -ne (Get-SourceKey $Source))) {
    Step 'Moving pcb_ai to its new address'
    Write-Host "  from $Was"
    Write-Host "  to   $Source"
    $old = Find-Runtime
    if ($old) {
        # Unregisters Copilot's folder (set up again below); data stays.
        & $old -I -m pcb_ai remove | Out-Null
    }
    $r = Invoke-Claude @('plugin', 'uninstall', $PluginId)
    if ($r.Code -eq 0) { Ok 'plugin from the old address uninstalled' } else { Warn $r.Text }
    $r = $null
    foreach ($try in 1..3) {
        $r = Invoke-Claude @('plugin', 'marketplace', 'remove', 'pcb_ai')
        if ($r.Code -eq 0 -or $r.Text -notmatch 'in use|EPERM|EBUSY') { break }
        Start-Sleep -Seconds 5
    }
    if ($r.Code -ne 0 -and (Test-Path $PluginDir)) {
        Stop-Install ("removing the old pcb_ai marketplace failed. If it says the folder is in use, " +
                      "close VS Code and run this again.`n$($r.Text)")
    }
    Ok 'old address removed'
}

# ---------------------------------------------------------------- 2. plugin
Step 'Installing the pcb_ai plugin for Claude Code'
Write-Host '  (Git may open a browser window once to sign in to GitHub.)'
if (Test-Path (Join-Path $PluginDir '.claude-plugin\marketplace.json')) {
    # rc3 pointed Copilot at the marketplace copy; VS Code then watches it
    # and Claude Code cannot replace it. Drop that entry first (setup below
    # registers the installed version instead).
    $old = Find-Runtime
    $settings = Join-Path $env:APPDATA 'Code\User\settings.json'
    if ($old -and (Test-Path $settings)) {
        # Single quotes only: Windows PowerShell drops double quotes inside
        # arguments it passes to a program.
        $fix = 'import json,os,shutil,sys;p=sys.argv[1];m=os.path.normcase(sys.argv[2])' +
               ';s=json.load(open(p,encoding=''utf-8-sig''));l=s.get(''chat.pluginLocations'') or {}' +
               ';k=[x for x in l if os.path.normcase(os.path.normpath(x))==m]' +
               ';k and (shutil.copy2(p,p+''.bak''),[l.pop(x) for x in k],open(p,''w'',encoding=''utf-8'').write(json.dumps(s,indent=4)+chr(10)))' +
               ';print(''released'' if k else '''')'
        $released = & $old -I -c $fix $settings ([IO.Path]::GetFullPath($PluginDir)) 2>$null
        if ($released -eq 'released') { Ok 'Copilot let go of the marketplace folder'; Start-Sleep -Seconds 3 }
    }
    $r = $null
    foreach ($try in 1..3) {
        $r = Invoke-Claude @('plugin', 'marketplace', 'update', 'pcb_ai')
        if ($r.Code -eq 0 -or $r.Text -notmatch 'in use|EPERM|EBUSY') { break }
        Start-Sleep -Seconds 5
    }
    if ($r.Code -ne 0) {
        Stop-Install ("updating the pcb_ai marketplace failed. If it says the folder is in use, " +
                      "close VS Code and run this again.`n$($r.Text)")
    }
    Ok 'marketplace updated'
} else {
    $r = Invoke-Claude @('plugin', 'marketplace', 'add', $Repo)
    if ($r.Code -ne 0) {
        Stop-Install ("adding the marketplace failed. Check that your GitHub account can open " +
                      "$Repo (ask for read access).`n$($r.Text)")
    }
    Ok 'marketplace added'
}
$r = Invoke-Claude @('plugin', 'install', $PluginId)
if ($r.Code -ne 0) { Stop-Install "installing the plugin failed:`n$($r.Text)" }
# 'install' leaves an installed plugin at its old version; 'update' moves
# it to the marketplace's (measured 2026-11-08: rc2 stayed after install).
$r = Invoke-Claude @('plugin', 'update', $PluginId)
if ($r.Code -ne 0) { Warn "updating the plugin reported: $($r.Text)" }
$listed = (Invoke-Claude @('plugin', 'list')).Text -split "`n"
$at = [array]::FindIndex($listed, [Predicate[string]]{ param($l) $l -match [regex]::Escape($PluginId) })
$version = if ($at -ge 0) { ($listed[$at..($at + 3)] | Select-String 'Version:\s*(\S+)' | Select-Object -First 1).Matches.Groups[1].Value }
Ok "plugin installed and enabled (version $version)"
$Python = Find-Runtime
if (-not $Python) { Stop-Install "the installed plugin has no runtime (looked in $PluginDir and the plugin cache)" }

Step "Installing pcb_ai's Python libraries"
Write-Host '  (pip, from the libraries that come with the plugin; no download, about a minute)'
$pkgArgs = @('-I', '-m', 'pcb_ai', 'packages', 'install')
if ($Wheelhouse) { $pkgArgs += @('--find-links', (Resolve-Path $Wheelhouse).Path) }
& $Python @pkgArgs
if ($LASTEXITCODE -ne 0) {
    Stop-Install ("pip could not install the libraries (see above). Check that " +
                  "$env:LOCALAPPDATA\pcb_ai can be written (disk space, company folder rules) " +
                  "and run this again.")
}
Ok 'Python libraries installed'

# ---------------------------------------------------------------- 3-5. setup
Step 'Preparing this PC'
$setupArgs = @('-I', '-m', 'pcb_ai', 'setup')
if ($Copilot) { $setupArgs += '--copilot' }
if (-not $KeepOld) { $setupArgs += '--clean-old' }
$env:PCB_AI_CLAUDE = $script:Claude
& $Python @setupArgs
if ($LASTEXITCODE -ne 0) { Stop-Install 'pcb_ai setup reported a failure (see above).' }
$Info = & $Python -I -m pcb_ai info | Out-String | ConvertFrom-Json
$Launcher = Join-Path $Info.home 'Start pcb_ai in Altium.cmd'

# ---------------------------------------------------------------- 6. shortcut
if (-not $NoShortcut -and (Test-Path $Launcher)) {
    Step 'Desktop shortcut'
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut((Join-Path $Desktop $ShortcutName))
    $lnk.TargetPath = $Launcher
    $lnk.WorkingDirectory = $Info.home
    $lnk.Description = 'Start the pcb_ai bridge in the running Altium Designer'
    if ($Altium) { $lnk.IconLocation = "$Altium,0" }
    $lnk.Save()
    Ok "$ShortcutName on the desktop"
}

# ---------------------------------------------------------------- 7. bridge + check
$running = Get-Process -Name X2 -ErrorAction SilentlyContinue
$live = $false
if ($running) {
    Step 'Altium is running'
    if (Ask 'Start the pcb_ai bridge in Altium now?') {
        & $Python -I -m pcb_ai relaunch
        $live = ($LASTEXITCODE -eq 0)
    } else {
        Write-Host '  Not started. Use the desktop shortcut when you are ready.'
    }
}
Step 'Checking the installation'
if ($live) { & $Python -I -m pcb_ai doctor } else { & $Python -I -m pcb_ai doctor --offline }

Write-Host ""
Write-Host "pcb_ai is installed." -ForegroundColor Green
Write-Host "  1. Restart VS Code (or Claude Code) so it loads the plugin."
Write-Host "  2. Open Altium Designer; double-click 'Start pcb_ai in Altium' on the desktop"
Write-Host "     (or let the AI start it; it asks first)."
Write-Host "  3. In Claude Code type /pcb_ai, e.g. /pcb_ai check the setup"
if ($Copilot) {
    Write-Host "     In GitHub Copilot Chat (Agent mode) the same skill is available as /pcb_ai."
}
Write-Host "  Uninstall: run this script with -Uninstall (your data folder stays)."
Wait-Close
