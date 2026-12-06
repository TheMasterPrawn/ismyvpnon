<#
.SYNOPSIS
    Installs, updates or removes ismyvpnon.

.DESCRIPTION
    Run from any PowerShell window (Windows PowerShell 5.1 or PowerShell 7):

        irm https://raw.githubusercontent.com/TheMasterPrawn/ismyvpnon/main/install.ps1 | iex

    It:
      1. Checks for PowerShell 7, and offers to install it with winget if missing.
      2. Downloads ismyvpnon.ps1 and gamewatch.ps1 to %LOCALAPPDATA%\ismyvpnon.
      3. Adds that folder to your PATH, so you can run ismyvpnon from anywhere.
      4. Makes the game watcher start when you sign in, and starts it now.
         It shows an icon in the system tray.
      5. Adds "Is my VPN on" to the Start menu, to start it again after Exit.

    Run it again to update. Your gamewatch.json settings are kept.

    To uninstall:

        & ([scriptblock]::Create((irm https://raw.githubusercontent.com/TheMasterPrawn/ismyvpnon/main/install.ps1))) -Uninstall

.PARAMETER Uninstall
    Stop the watcher, remove it from sign-in, remove the folder from PATH and
    delete the installed files.

.PARAMETER From
    Where to get the scripts: the GitHub repository by default, or a local
    folder (for testing changes before they are published).
#>
param(
    [switch]$Uninstall,
    [string]$From = 'https://raw.githubusercontent.com/TheMasterPrawn/ismyvpnon/main'
)

# Works in Windows PowerShell 5.1 as well as PowerShell 7.
$ErrorActionPreference = 'Stop'
$installDir = Join-Path $env:LOCALAPPDATA 'ismyvpnon'
$files = @('ismyvpnon.ps1', 'gamewatch.ps1')

function Write-Step([string]$text) { Write-Host "==> $text" -ForegroundColor Cyan }
function Write-Done([string]$text) { Write-Host "    $text" -ForegroundColor Green }

function Find-Pwsh {
    $command = Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    $default = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
    if (Test-Path $default) { return $default }
    return $null
}

# Run gamewatch.ps1 from the install folder with PowerShell 7.
function Invoke-GameWatch([string]$pwsh, [string]$argument) {
    $script = Join-Path $installDir 'gamewatch.ps1'
    if ($pwsh -and (Test-Path $script)) {
        & $pwsh -NoProfile -ExecutionPolicy Bypass -File $script $argument | Out-Null
    }
}

function Set-UserPath([bool]$add) {
    # Read and write the registry value directly, so entries such as
    # %USERPROFILE%\... stay as they are instead of being expanded.
    $key = Get-Item 'HKCU:\Environment'
    $current = $key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    $parts = @($current -split ';' | Where-Object { $_ -and $_.TrimEnd('\') -ne $installDir })
    if ($add) { $parts += $installDir }
    $new = $parts -join ';'
    if ($new -ne $current) {
        $kind = if ($key.GetValueNames() -contains 'Path') { $key.GetValueKind('Path') } else { 'ExpandString' }
        Set-ItemProperty 'HKCU:\Environment' -Name Path -Value $new -Type $kind
        # Tell Windows the environment changed (setting a variable this way broadcasts it).
        [Environment]::SetEnvironmentVariable('ISMYVPNON_REFRESH', '1', 'User')
        [Environment]::SetEnvironmentVariable('ISMYVPNON_REFRESH', $null, 'User')
    }

    $session = @($env:Path -split ';' | Where-Object { $_ -and $_.TrimEnd('\') -ne $installDir })
    if ($add) { $session += $installDir }
    $env:Path = $session -join ';'
}

# A Start menu shortcut that starts the watcher, for after you choose Exit in its tray menu.
$startMenuShortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Is my VPN on.lnk'

function New-StartMenuShortcut([string]$pwsh) {
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($startMenuShortcut)
    $shortcut.TargetPath = $pwsh
    $shortcut.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f (Join-Path $installDir 'gamewatch.ps1')
    $shortcut.WorkingDirectory = $installDir
    $shortcut.WindowStyle = 7   # minimized
    $shortcut.Description = 'Warns you when you play a game with your VPN on'
    $icon = Join-Path $installDir 'ismyvpnon.ico'
    if (Test-Path $icon) { $shortcut.IconLocation = "$icon,0" }
    $shortcut.Save()
}

#region Uninstall

if ($Uninstall) {
    $pwsh = Find-Pwsh
    Write-Step 'Stopping the game watcher'
    Invoke-GameWatch $pwsh '-Stop'
    Write-Step 'Removing it from sign-in'
    Invoke-GameWatch $pwsh '-UninstallStartup'
    $shortcut = Join-Path ([Environment]::GetFolderPath('Startup')) 'gamewatch.lnk'
    Remove-Item $shortcut -ErrorAction SilentlyContinue
    Write-Step 'Removing it from the Start menu'
    Remove-Item $startMenuShortcut -ErrorAction SilentlyContinue
    Write-Step 'Removing it from PATH'
    Set-UserPath $false
    Write-Step "Deleting $installDir"
    Remove-Item $installDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host ''
    Write-Host 'ismyvpnon is uninstalled.' -ForegroundColor Green
    return
}

#endregion

#region Install

Write-Host ''
Write-Host 'Installing ismyvpnon' -ForegroundColor White
Write-Host ''

# 1. PowerShell 7
Write-Step 'Checking for PowerShell 7'
$pwsh = Find-Pwsh
if (-not $pwsh) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw 'PowerShell 7 is needed. Install it from https://aka.ms/powershell, then run this installer again.'
    }
    $answer = Read-Host '    PowerShell 7 is needed. Install it now with winget? [Y/n]'
    if ($answer -and $answer -notmatch '^[Yy]') {
        throw 'PowerShell 7 is needed. Install it from https://aka.ms/powershell, then run this installer again.'
    }
    winget install --id Microsoft.PowerShell --source winget --accept-package-agreements --accept-source-agreements
    $pwsh = Find-Pwsh
    if (-not $pwsh) {
        throw 'PowerShell 7 did not install. Install it from https://aka.ms/powershell, then run this installer again.'
    }
}
Write-Done "Found $pwsh"

# 2. Download the scripts.
Write-Step "Downloading to $installDir"
$null = New-Item -ItemType Directory -Path $installDir -Force
if ($From -match '^https?://') {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
}
foreach ($file in $files) {
    $target = Join-Path $installDir $file
    if ($From -match '^https?://') {
        Invoke-WebRequest -Uri "$From/$file" -OutFile $target -UseBasicParsing
    }
    else {
        Copy-Item -LiteralPath (Join-Path $From $file) -Destination $target -Force
    }
    Unblock-File -LiteralPath $target
    Write-Done $file
}
# The eye icon for the Start menu, drawn by the watcher so it matches its tray icon.
Invoke-GameWatch $pwsh '-ExportIcon'
if (Test-Path (Join-Path $installDir 'ismyvpnon.ico')) { Write-Done 'ismyvpnon.ico' }

# 3. PATH
Write-Step 'Adding it to PATH'
Set-UserPath $true
Write-Done 'You can run ismyvpnon from any PowerShell 7 window (open a new one first).'

# 4. Start at sign-in, and start now.
Write-Step 'Starting the game watcher, now and whenever you sign in'
# Stop any watcher already running (an older version, or a copy elsewhere): only one can run.
Invoke-GameWatch $pwsh '-Stop'
Invoke-GameWatch $pwsh '-InstallStartup'
Start-Process -FilePath $pwsh -WindowStyle Hidden -ArgumentList (
    '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f (Join-Path $installDir 'gamewatch.ps1'))
Write-Done 'Running in the background.'

# 5. Start menu
Write-Step 'Adding "Is my VPN on" to the Start menu'
New-StartMenuShortcut $pwsh

Write-Host ''
Write-Host 'ismyvpnon is installed.' -ForegroundColor Green
Write-Host ''
Write-Host 'Start a game with your VPN on and a banner will warn you.'
Write-Host ''
Write-Host 'Look for the glowing eye icon in the system tray, next to the clock. If you'
Write-Host 'can''t see it, click the ^ arrow. Right-click it to pause watching, show a test banner, or exit.'
Write-Host 'After Exit, start it again from the Start menu: "Is my VPN on".'
Write-Host ''

#endregion
