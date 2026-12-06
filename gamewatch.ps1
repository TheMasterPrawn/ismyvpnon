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

    While it runs, an icon in the system tray shows what it is doing. Right-click
    it to pause or resume watching, show a test banner, choose whether it starts
    when you sign in, or exit.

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

.PARAMETER ExportIcon
    Save the eye icon as ismyvpnon.ico next to this script, for shortcuts.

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
    [switch]$Stop,

    [Parameter(ParameterSetName = 'Icon')]
    [switch]$ExportIcon
)

$ErrorActionPreference = 'Stop'

$vpnCheck     = Join-Path $PSScriptRoot 'ismyvpnon.ps1'
$configPath   = Join-Path $PSScriptRoot 'gamewatch.json'
$shortcutPath = Join-Path ([Environment]::GetFolderPath('Startup')) 'gamewatch.lnk'
$pwsh         = (Get-Process -Id $PID).Path

# Named signals other copies of this script use to talk to the running watcher.
$stopSignalName = 'Local\ismyvpnon-gamewatch-stop'
$showSignalName = 'Local\ismyvpnon-gamewatch-show'
$iconPath       = Join-Path $PSScriptRoot 'ismyvpnon.ico'

#region The eye icon

Add-Type -AssemblyName System.Drawing

# Colours for each state: the eye's bright centre, its fiery edge, the dark rim, and the pupil.
$eyePalettes = @{
    Watching = @{ Centre = '#FFF3A0'; Edge = '#FF7A00'; Rim = '#5C1A00'; Pupil = '#140400' }   # amber: watching
    Warning  = @{ Centre = '#FFB199'; Edge = '#E00000'; Rim = '#3D0000'; Pupil = '#0A0000' }   # red: VPN on while playing
    Paused   = @{ Centre = '#E6E6E6'; Edge = '#8C8C8C'; Rim = '#3A3A3A'; Pupil = '#202020' }   # grey: paused
}

# Draw a fiery eye whose pupil is an Ethernet socket, size by size pixels.
function New-EyeBitmap([int]$size, [string]$state) {
    $p = $eyePalettes[$state]
    $colour = { param($html, $alpha = 255) [System.Drawing.Color]::FromArgb($alpha, [System.Drawing.ColorTranslator]::FromHtml($html)) }
    $s = [float]$size

    $bitmap = [System.Drawing.Bitmap]::new($size, $size)
    $g = [System.Drawing.Graphics]::FromImage($bitmap)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)

    # An almond-shaped eye across the middle of the square.
    $almond = {
        param([float]$inset, [float]$height)
        $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
        $left = [System.Drawing.PointF]::new($inset, $s / 2)
        $right = [System.Drawing.PointF]::new($s - $inset, $s / 2)
        $top = $s / 2 - $height
        $bottom = $s / 2 + $height
        $path.AddBezier($left, [System.Drawing.PointF]::new($s * 0.3, $top), [System.Drawing.PointF]::new($s * 0.7, $top), $right)
        $path.AddBezier($right, [System.Drawing.PointF]::new($s * 0.7, $bottom), [System.Drawing.PointF]::new($s * 0.3, $bottom), $left)
        $path.CloseFigure()
        $path
    }

    # Flames licking out all round the eye: uneven spikes, fading outwards.
    $flames = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $points = [System.Collections.Generic.List[System.Drawing.PointF]]::new()
    $reach = @(0.50, 0.40, 0.47, 0.36, 0.50, 0.42, 0.46, 0.37, 0.49, 0.41, 0.45, 0.36, 0.50, 0.40, 0.47, 0.38, 0.49, 0.42)
    for ($i = 0; $i -lt 36; $i++) {
        $angle = [Math]::PI * 2 * $i / 36
        $radius = if ($i % 2) { $s * 0.34 } else { $s * $reach[($i / 2) % $reach.Count] }
        $points.Add([System.Drawing.PointF]::new($s / 2 + $radius * [Math]::Cos($angle), $s / 2 + $radius * 0.95 * [Math]::Sin($angle)))
    }
    $flames.AddPolygon($points.ToArray())
    $flameBrush = [System.Drawing.Drawing2D.PathGradientBrush]::new($flames)
    $flameBrush.CenterColor = & $colour $p.Edge 255
    $flameBrush.SurroundColors = @(& $colour $p.Edge 0)
    $flameBrush.FocusScales = [System.Drawing.PointF]::new(0.55, 0.55)
    $g.FillPath($flameBrush, $flames)

    # Glow around the eye.
    $glow = & $almond 0 ($s * 0.52)
    $glowBrush = [System.Drawing.Drawing2D.PathGradientBrush]::new($glow)
    $glowBrush.CenterColor = & $colour $p.Edge 200
    $glowBrush.SurroundColors = @(& $colour $p.Edge 0)
    $g.FillPath($glowBrush, $glow)

    # The eye: bright in the middle, burning out to the edge, with a dark rim.
    $eye = & $almond ($s * 0.04) ($s * 0.40)
    $eyeBrush = [System.Drawing.Drawing2D.PathGradientBrush]::new($eye)
    $eyeBrush.CenterColor = & $colour $p.Centre
    $eyeBrush.SurroundColors = @(& $colour $p.Edge)
    $eyeBrush.FocusScales = [System.Drawing.PointF]::new(0.15, 0.3)
    $g.FillPath($eyeBrush, $eye)
    $g.DrawPath([System.Drawing.Pen]::new((& $colour $p.Rim), [Math]::Max(1, $s / 24)), $eye)

    # A darker round iris, burning brighter towards its middle.
    $irisRadius = $s * 0.27
    $iris = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $iris.AddEllipse($s / 2 - $irisRadius, $s / 2 - $irisRadius, $irisRadius * 2, $irisRadius * 2)
    $irisBrush = [System.Drawing.Drawing2D.PathGradientBrush]::new($iris)
    $irisBrush.CenterColor = & $colour $p.Edge
    $irisBrush.SurroundColors = @(& $colour $p.Rim)
    $g.SetClip($eye)   # keep the iris inside the eye
    $g.FillPath($irisBrush, $iris)
    $g.ResetClip()
    $g.DrawPath([System.Drawing.Pen]::new((& $colour $p.Rim), [Math]::Max(1, $s / 24)), $eye)

    # The pupil is an Ethernet socket, seen face-on: a square opening with the
    # latch notch at the bottom and gold contacts along the top.
    $socketWidth = [Math]::Max(5, [Math]::Round($s * 0.30))
    $socketHeight = [Math]::Max(4, [Math]::Round($s * 0.22))
    $notchWidth = [Math]::Max(2, [Math]::Round($s * 0.13))
    $notchHeight = [Math]::Max(1, [Math]::Round($s * 0.07))
    $left = [Math]::Round(($s - $socketWidth) / 2)
    $top = [Math]::Round(($s - $socketHeight - $notchHeight) / 2)
    $notchLeft = [Math]::Round(($s - $notchWidth) / 2)
    $socket = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $socket.AddPolygon([System.Drawing.PointF[]]@(
        [System.Drawing.PointF]::new($left, $top)
        [System.Drawing.PointF]::new($left + $socketWidth, $top)
        [System.Drawing.PointF]::new($left + $socketWidth, $top + $socketHeight)
        [System.Drawing.PointF]::new($notchLeft + $notchWidth, $top + $socketHeight)
        [System.Drawing.PointF]::new($notchLeft + $notchWidth, $top + $socketHeight + $notchHeight)
        [System.Drawing.PointF]::new($notchLeft, $top + $socketHeight + $notchHeight)
        [System.Drawing.PointF]::new($notchLeft, $top + $socketHeight)
        [System.Drawing.PointF]::new($left, $top + $socketHeight)
    ))
    $g.FillPath([System.Drawing.SolidBrush]::new((& $colour $p.Pupil)), $socket)

    # Eight contacts, once there's room to see them.
    if ($size -ge 24) {
        $pinColour = if ($state -eq 'Paused') { '#BDBDBD' } else { '#F2C14E' }
        $pinPen = [System.Drawing.Pen]::new((& $colour $pinColour), [Math]::Max(1, $s / 64))
        $pinGap = $socketWidth / 9
        for ($pin = 1; $pin -le 8; $pin++) {
            $x = $left + $pinGap * $pin
            $g.DrawLine($pinPen, $x, $top + $socketHeight * 0.12, $x, $top + $socketHeight * 0.45)
        }
    }

    $g.Dispose()
    $bitmap
}

# The eye as .ico file bytes, holding every size Windows asks for.
function New-EyeIco([string]$state, [int[]]$sizes = @(16, 20, 24, 32, 40, 48, 64, 256)) {
    $images = [System.Collections.Generic.List[byte[]]]::new()
    foreach ($size in $sizes) {
        $stream = [IO.MemoryStream]::new()
        (New-EyeBitmap $size $state).Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
        $images.Add($stream.ToArray())
    }
    $out = [IO.MemoryStream]::new()
    $writer = [IO.BinaryWriter]::new($out)
    $writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]$sizes.Count)   # icon file header
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $dimension = [byte]($sizes[$i] % 256)   # 0 means 256
        $writer.Write($dimension); $writer.Write($dimension)
        $writer.Write([byte]0); $writer.Write([byte]0)
        $writer.Write([uint16]1); $writer.Write([uint16]32)
        $writer.Write([uint32]$images[$i].Length); $writer.Write([uint32]$offset)
        $offset += $images[$i].Length
    }
    foreach ($image in $images) { $writer.Write($image) }
    $writer.Flush()
    $out.ToArray()
}

if ($ExportIcon) {
    [IO.File]::WriteAllBytes($iconPath, (New-EyeIco 'Watching'))
    "Saved $iconPath"
    return
}

#endregion

#region Start at sign-in

function Install-Startup {
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    # Prefer pwsh from PATH: the running process's path can include a version
    # number (Microsoft Store installs) that changes when PowerShell updates.
    $shortcut.TargetPath = (Get-Command pwsh -ErrorAction SilentlyContinue).Source ?? $pwsh
    $shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
    $shortcut.WorkingDirectory = $PSScriptRoot
    $shortcut.WindowStyle = 7   # minimized
    if (Test-Path $iconPath) { $shortcut.IconLocation = "$iconPath,0" }
    $shortcut.Save()
}

function Uninstall-Startup {
    Remove-Item $shortcutPath -ErrorAction SilentlyContinue
}

if ($InstallStartup) {
    Install-Startup
    "gamewatch will start when you sign in. Shortcut: $shortcutPath"
    return
}

if ($UninstallStartup) {
    Uninstall-Startup
    'gamewatch will no longer start when you sign in.'
    return
}

#endregion

#region Stop

if ($Stop) {
    $findWatchers = {
        Get-CimInstance Win32_Process -Filter "Name = 'pwsh.exe'" |
            Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'gamewatch\.ps1' }
    }
    $watchers = @(& $findWatchers)
    if (-not $watchers) {
        'gamewatch is not running.'
        return
    }

    # Ask the watcher to close itself, so its tray icon and banner go too.
    $signal = $null
    if ([System.Threading.EventWaitHandle]::TryOpenExisting($stopSignalName, [ref]$signal)) {
        $null = $signal.Set()
        $deadline = (Get-Date).AddSeconds(5)
        while ((Get-Date) -lt $deadline -and @(& $findWatchers).Count -gt 0) { Start-Sleep -Milliseconds 200 }
    }

    # Anything still running (an older version, or one not responding) is closed by force.
    $left = @(& $findWatchers)
    if ($left) {
        $banners = @(Get-CimInstance Win32_Process -Filter "Name = 'pwsh.exe'" |
            Where-Object { $_.ParentProcessId -in $left.ProcessId -and $_.CommandLine -match '-Banner' })
        foreach ($process in $left + $banners) {
            Stop-Process -Id $process.ProcessId -ErrorAction SilentlyContinue
        }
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

function Start-PwshHidden([string]$arguments) {
    Start-Process $pwsh -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden $arguments" `
        -WindowStyle Hidden -PassThru
}

function Start-Banner([string[]]$names) {
    $message = "$($names -join ', ') is running. Turn the VPN off to avoid extra latency." -replace '"', "'"
    $script:bannerProcess = Start-PwshHidden "-File `"$vpnCheck`" -Banner -IntervalSeconds $interval -Message `"$message`""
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

#region Tray icon

Add-Type -AssemblyName System.Windows.Forms

# The eye, sized for the tray at the current display scaling.
$traySize = [System.Windows.Forms.SystemInformation]::SmallIconSize
$icons = @{}
foreach ($state in 'Watching', 'Warning', 'Paused') {
    $icons[$state] = [System.Drawing.Icon]::new([IO.MemoryStream]::new((New-EyeIco $state)), $traySize)
}

$tray = [System.Windows.Forms.NotifyIcon]::new()
$menu = [System.Windows.Forms.ContextMenuStrip]::new()

$title = $menu.Items.Add('Is my VPN on?')
$title.Enabled = $false
$menu.Items.Add('-') | Out-Null

$watchItem = [System.Windows.Forms.ToolStripMenuItem]::new('Watching for games')
$watchItem.CheckOnClick = $true
$watchItem.Checked = $true
$watchItem.Add_Click({
    $script:paused = -not $watchItem.Checked
    if ($script:paused) {
        Stop-Banner
        $script:dismissed = $false
        Write-Log 'Paused'
    }
    else {
        Write-Log 'Resumed'
        $script:nextCheck = Get-Date
    }
    Update-Tray
})
$menu.Items.Add($watchItem) | Out-Null

$testItem = $menu.Items.Add('Show test banner')
$testItem.Add_Click({ $null = Start-PwshHidden "-File `"$vpnCheck`" -TestBanner" })

$startupItem = [System.Windows.Forms.ToolStripMenuItem]::new('Start when I sign in')
$startupItem.CheckOnClick = $true
$startupItem.Add_Click({
    if ($startupItem.Checked) { Install-Startup; Write-Log 'Will start at sign-in' }
    else { Uninstall-Startup; Write-Log 'Will not start at sign-in' }
})
$menu.Items.Add($startupItem) | Out-Null
# Refresh the tick each time the menu opens, in case it was changed elsewhere.
$menu.Add_Opening({ $startupItem.Checked = Test-Path $shortcutPath })

$menu.Items.Add('-') | Out-Null
$exitItem = $menu.Items.Add('Exit')
$exitItem.Add_Click({ $script:exitRequested = $true })

$tray.ContextMenuStrip = $menu

# Show the icon and hover text for the current state.
function Update-Tray {
    $names = @($games.Values | Sort-Object -Unique) -join ', '
    if ($script:paused) {
        $tray.Icon = $icons.Paused
        $text = 'Paused: not watching for games'
    }
    elseif ($script:bannerProcess) {
        $tray.Icon = $icons.Warning
        $text = "VPN is on while playing $names"
    }
    elseif ($games.Count -gt 0 -and $script:dismissed) {
        $tray.Icon = $icons.Warning
        $text = "VPN is on while playing $names (dismissed)"
    }
    elseif ($games.Count -gt 0) {
        $tray.Icon = $icons.Watching
        $text = "Playing $names, VPN off"
    }
    else {
        $tray.Icon = $icons.Watching
        $text = 'Watching for games'
    }
    $text = "Is my VPN on? $text"
    # Windows limits the hover text to 127 characters.
    $tray.Text = if ($text.Length -gt 127) { $text.Substring(0, 124) + '...' } else { $text }
}

#endregion

#region Watch

$knownPids = [System.Collections.Generic.HashSet[int]]::new()
$games = @{}          # process id -> game name
$dismissed = $false
$paused = $false
$exitRequested = $false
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

function Invoke-Check {
    Update-Games

    if ($games.Count -eq 0) {
        # No game running: close any banner and start fresh next game.
        $script:dismissed = $false
        Stop-Banner
    }
    elseif ($script:bannerProcess) {
        # The banner checks the VPN itself; just notice when it closes.
        if ($script:bannerProcess.HasExited) {
            if ($script:bannerProcess.ExitCode -eq 0) {
                $script:dismissed = $true
                Write-Log 'Banner dismissed'
            }
            else {
                Write-Log 'VPN turned off; banner closed'
            }
            $script:bannerProcess = $null
        }
    }
    elseif ($script:dismissed) {
        # Show the banner again only after the VPN has gone off.
        if (-not (& $vpnCheck -Quiet)) { $script:dismissed = $false }
    }
    else {
        $vpn = & $vpnCheck -AsObject
        if ($vpn.VpnOn) {
            Start-Banner @($games.Values | Sort-Object -Unique)
            Write-Log "VPN on ($($vpn.Interface)); banner shown"
        }
    }
}

# Only one watcher at a time. A second copy asks the running one to say where it is, then exits.
$mutex = [System.Threading.Mutex]::new($false, 'Local\ismyvpnon-gamewatch')
try { $owned = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $owned = $true }
if (-not $owned) {
    $signal = $null
    if ([System.Threading.EventWaitHandle]::TryOpenExisting($showSignalName, [ref]$signal)) { $null = $signal.Set() }
    Write-Host 'gamewatch is already running. Look for its icon in the system tray.'
    return
}

$stopSignal = [System.Threading.EventWaitHandle]::new($false, 'AutoReset', $stopSignalName)
$showSignal = [System.Threading.EventWaitHandle]::new($false, 'AutoReset', $showSignalName)

Update-Tray
$tray.Visible = $true
Write-Log "Watching for games. Checking every $interval seconds. Press Ctrl+C to stop."

$nextCheck = Get-Date
try {
    while (-not $exitRequested) {
        # Keep the tray icon and its menu responsive.
        [System.Windows.Forms.Application]::DoEvents()

        if ($stopSignal.WaitOne(0)) { Write-Log 'Asked to stop'; break }
        if ($showSignal.WaitOne(0)) {
            $tray.ShowBalloonTip(5000, 'Is my VPN on?', 'Already running. Right-click the eye icon in the system tray to pause or exit.', 'Info')
        }

        if ((Get-Date) -lt $nextCheck) {
            Start-Sleep -Milliseconds 100
            continue
        }
        $nextCheck = (Get-Date).AddSeconds($interval)

        if (-not $paused) {
            try { Invoke-Check } catch { Write-Log "Error: $_" }
        }
        Update-Tray
    }
}
finally {
    Stop-Banner
    $tray.Visible = $false
    $tray.Dispose()
    $mutex.ReleaseMutex()
    Write-Log 'Stopped'
}

#endregion
