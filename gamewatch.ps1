<#
.SYNOPSIS
    Shows a warning over your game when you play with the VPN on.

.DESCRIPTION
    Runs in the background and watches for programs starting from your game
    folders. While a game is running, it checks the VPN every few seconds. If
    the VPN is on, it runs ismyvpnon.ps1 -Banner, which shows a red "VPN IS ON"
    banner at the top of the screen, over the game, with a sound, because a VPN
    adds latency, which matters most in fighting games.

    The banner closes by itself when you turn the VPN off or close the game.
    Dismiss hides it until the game closes or the VPN goes off and on again.

    Game folders are found automatically for Steam, Epic Games and GOG.
    Add others, and programs to ignore, in gamewatch.json next to this script:

        {
            "GameFolders": [ "D:\\Games" ],
            "Exclude": [ "SomeTool" ],
            "IntervalSeconds": 3
        }

    ismyvpnon.ps1 must be in the same folder as this script.

.PARAMETER ListFolders
    Print the game folders being watched, then exit.

.PARAMETER InstallStartup
    Start gamewatch automatically when you sign in to Windows.

.PARAMETER UninstallStartup
    Stop starting gamewatch when you sign in.

.PARAMETER Stop
    Stop a running gamewatch, and any banner it is showing. It still starts
    at your next sign-in unless you also use -UninstallStartup.

.EXAMPLE
    ./gamewatch.ps1

.EXAMPLE
    ./gamewatch.ps1 -InstallStartup

.EXAMPLE
    ./gamewatch.ps1 -Stop
#>
#Requires -Version 7
[CmdletBinding(DefaultParameterSetName = 'Watch')]
param(
    [Parameter(ParameterSetName = 'List')]
    [switch]$ListFolders,

    [Parameter(ParameterSetName = 'Install')]
    [switch]$InstallStartup,

    [Parameter(ParameterSetName = 'Uninstall')]
    [switch]$UninstallStartup,

    [Parameter(ParameterSetName = 'Stop')]
    [switch]$Stop
)

$ErrorActionPreference = 'Stop'

$vpnCheck     = Join-Path $PSScriptRoot 'ismyvpnon.ps1'
$configPath   = Join-Path $PSScriptRoot 'gamewatch.json'
$shortcutPath = Join-Path ([Environment]::GetFolderPath('Startup')) 'gamewatch.lnk'
$pwsh         = (Get-Process -Id $PID).Path

#region Start at sign-in

if ($InstallStartup) {
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    # Prefer pwsh from PATH: the running process's path can include a version
    # number (Microsoft Store installs) that changes when PowerShell updates.
    $shortcut.TargetPath = (Get-Command pwsh -ErrorAction SilentlyContinue).Source ?? $pwsh
    $shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
    $shortcut.WorkingDirectory = $PSScriptRoot
    $shortcut.WindowStyle = 7   # minimized
    $shortcut.Save()
    "gamewatch will start when you sign in. Shortcut: $shortcutPath"
    return
}

if ($UninstallStartup) {
    Remove-Item $shortcutPath -ErrorAction SilentlyContinue
    'gamewatch will no longer start when you sign in.'
    return
}

#endregion

#region Stop

if ($Stop) {
    $all = Get-CimInstance Win32_Process -Filter "Name = 'pwsh.exe'"
    $watchers = @($all | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'gamewatch\.ps1' })
    if (-not $watchers) {
        'gamewatch is not running.'
        return
    }
    # Banners the watchers started, so none is left on screen.
    $banners = @($all | Where-Object { $_.ParentProcessId -in $watchers.ProcessId -and $_.CommandLine -match '-Banner' })
    foreach ($process in $watchers + $banners) {
        Stop-Process -Id $process.ProcessId -ErrorAction SilentlyContinue
    }
    'gamewatch stopped.'
    if (Test-Path $shortcutPath) {
        'It will start again when you sign in. To stop that too, run: ./gamewatch.ps1 -UninstallStartup'
    }
    return
}

#endregion

#region Settings

$config = if (Test-Path $configPath) { Get-Content $configPath -Raw | ConvertFrom-Json } else { $null }
$extraFolders = @($config.GameFolders | Where-Object { $_ })
$interval = if ($config.IntervalSeconds) { [int]$config.IntervalSeconds } else { 3 }

# Programs in game folders that aren't the game itself.
$excludePatterns = @(
    'crash', 'report', 'redist', 'setup', 'install', 'unins', 'prereq', 'dxsetup', 'dotnet'
    'anticheat', 'BEService', 'EOSBootstrapper', 'launcher', 'helper', 'updater', 'overlay'
    'webview', 'cefprocess', 'QtWebEngine'
) + @($config.Exclude | Where-Object { $_ })
$excludeRegex = ($excludePatterns | ForEach-Object { "(?:$_)" }) -join '|'

#endregion

#region Game folders

function Get-GameFolders {
    # Library folders hold one folder per game; the others are a single game's folder.
    $found = [System.Collections.Generic.List[object]]::new()
    function Add-Folder([string]$path, [bool]$library) {
        if (-not $path) { return }
        try { $full = [IO.Path]::GetFullPath($path).TrimEnd('\') + '\' } catch { return }
        if (Test-Path -LiteralPath $full) {
            $found.Add([pscustomobject]@{ Path = $full; Library = $library })
        }
    }

    # Steam: every library listed in libraryfolders.vdf.
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($steam) {
        $libraries = @($steam)
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            $libraries += [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"') |
                ForEach-Object { $_.Groups[1].Value -replace '\\\\', '\' }
        }
        foreach ($library in $libraries) { Add-Folder (Join-Path $library 'steamapps\common') $true }
    }

    # Epic Games: one manifest per installed game.
    $epic = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    Get-ChildItem $epic -Filter *.item -ErrorAction SilentlyContinue | ForEach-Object {
        try { Add-Folder (Get-Content $_.FullName -Raw | ConvertFrom-Json).InstallLocation $false } catch {}
    }

    # GOG: one registry key per installed game.
    Get-ChildItem 'HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games' -ErrorAction SilentlyContinue | ForEach-Object {
        Add-Folder (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).path $false
    }

    # Folders from gamewatch.json, treated as libraries (one folder per game).
    foreach ($folder in $extraFolders) { Add-Folder $folder $true }

    $found | Sort-Object Path -Unique
}

# The game's name: its folder in a library, or the game folder's own name.
function Get-GameName([string]$exePath, $folder) {
    if ($folder.Library) {
        $relative = $exePath.Substring($folder.Path.Length)
        if ($relative.Contains('\')) { return $relative.Split('\')[0] }
        return [IO.Path]::GetFileNameWithoutExtension($exePath)
    }
    return Split-Path $folder.Path.TrimEnd('\') -Leaf
}

if ($ListFolders) {
    Get-GameFolders
    return
}

#endregion

function Write-Log([string]$message) {
    Write-Host "[$(Get-Date -Format 'HH:mm:ss')] $message"
}

#region Banner

$bannerProcess = $null

function Start-Banner([string[]]$names) {
    $message = "$($names -join ', ') is running. Turn the VPN off to avoid extra latency." -replace '"', "'"
    $arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$vpnCheck`" -Banner " +
                 "-IntervalSeconds $interval -Message `"$message`""
    $script:bannerProcess = Start-Process $pwsh -ArgumentList $arguments -WindowStyle Hidden -PassThru
    $null = $script:bannerProcess.Handle   # keep a handle so the exit code can be read later
}

function Stop-Banner {
    if ($script:bannerProcess -and -not $script:bannerProcess.HasExited) {
        Stop-Process -Id $script:bannerProcess.Id -ErrorAction SilentlyContinue
        Write-Log 'Banner closed'
    }
    $script:bannerProcess = $null
}

#endregion

#region Watch

$knownPids = [System.Collections.Generic.HashSet[int]]::new()
$games = @{}          # process id -> game name
$dismissed = $false
$gameFolders = @()
$foldersLoaded = [datetime]::MinValue

function Update-Games {
    # Re-read the game folders now and then, to pick up newly installed games.
    if (((Get-Date) - $script:foldersLoaded).TotalMinutes -ge 5) {
        $script:gameFolders = @(Get-GameFolders)
        $script:foldersLoaded = Get-Date
    }

    $processes = [System.Diagnostics.Process]::GetProcesses()
    $running = [System.Collections.Generic.HashSet[int]]::new([int[]]$processes.Id)

    foreach ($id in @($games.Keys)) {
        if (-not $running.Contains($id)) {
            Write-Log "Game closed: $($games[$id])"
            $games.Remove($id)
        }
    }
    $knownPids.IntersectWith($running)

    # Only look at processes started since the last check.
    foreach ($process in $processes) {
        if (-not $knownPids.Add($process.Id)) { continue }
        $path = try { $process.MainModule.FileName } catch { $null }
        if (-not $path) { continue }
        $folder = $script:gameFolders | Where-Object { $path.StartsWith($_.Path, 'OrdinalIgnoreCase') } |
            Select-Object -First 1
        if (-not $folder) { continue }
        if ([IO.Path]::GetFileNameWithoutExtension($path) -match $excludeRegex) { continue }

        $games[$process.Id] = Get-GameName $path $folder
        Write-Log "Game started: $($games[$process.Id]) ($path)"
    }
}

# Only one watcher at a time.
$mutex = [System.Threading.Mutex]::new($false, 'Local\ismyvpnon-gamewatch')
try { $owned = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $owned = $true }
if (-not $owned) {
    Write-Host 'gamewatch is already running.'
    return
}

Write-Log "Watching for games. Checking every $interval seconds. Press Ctrl+C to stop."
try {
    while ($true) {
        try {
            Update-Games

            if ($games.Count -eq 0) {
                # No game running: close any banner and start fresh next game.
                $dismissed = $false
                Stop-Banner
            }
            elseif ($bannerProcess) {
                # The banner checks the VPN itself; just notice when it closes.
                if ($bannerProcess.HasExited) {
                    if ($bannerProcess.ExitCode -eq 0) {
                        $dismissed = $true
                        Write-Log 'Banner dismissed'
                    }
                    else {
                        Write-Log 'VPN turned off; banner closed'
                    }
                    $bannerProcess = $null
                }
            }
            elseif ($dismissed) {
                # Show the banner again only after the VPN has gone off.
                if (-not (& $vpnCheck -Quiet)) { $dismissed = $false }
            }
            else {
                $vpn = & $vpnCheck -AsObject
                if ($vpn.VpnOn) {
                    Start-Banner @($games.Values | Sort-Object -Unique)
                    Write-Log "VPN on ($($vpn.Interface)); banner shown"
                }
            }
        }
        catch {
            Write-Log "Error: $_"
        }

        Start-Sleep -Seconds $interval
    }
}
finally {
    Stop-Banner
    $mutex.ReleaseMutex()
}

#endregion
