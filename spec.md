I want a few things in PowerShell 7

## VPN Check

A script that checks to see if my vpn is on called ismyvpnon.ps1
I use proton vpn, but this solution shoujld be generic enough that it can work with other vpns as well

### Implemented: ismyvpnon.ps1

- Finds the network interface Windows uses to reach the internet (a route to 1.1.1.1, changeable with `-Target`) and checks whether it belongs to a VPN. A VPN client that is open but not connected counts as off.
- An interface counts as a VPN if its name or description matches common VPN adapters (Proton VPN, WireGuard, Wintun, OpenVPN/TAP, NordVPN, Mullvad, Cisco AnyConnect, GlobalProtect, Fortinet, Windows' own VPN) or it is a connected Windows VPN connection. `-Pattern` adds more names.
- Output: a readable summary by default, `True`/`False` with `-Quiet`, or an object for other scripts with `-AsObject`.
- Exit code 0 when the VPN is on, 1 when it is off.
- Tested with Proton VPN on and off (`ProtonVPN`, `WireGuard Tunnel`).

#### Banner

- `-Banner`: if the VPN is on, shows a red "VPN IS ON" banner at the top of the screen, over other windows, without taking focus from them.
- A voice says "Your VPN is on, you lunatic!" using Windows text to speech. `-Say` changes the line, `-Voice` picks the voice (for example Hazel, David or Zira), `-Silent` turns sound off. If speech fails, a Windows sound file plays instead.
- The banner rechecks the VPN every 3 seconds (`-IntervalSeconds`) and closes by itself when the VPN goes off (exit code 1), or when Dismiss is clicked (exit code 0).
- To avoid making games flicker, the banner changes the window order only when another window actually covers it, and then moves back on top without taking focus.
- `-Message` changes the banner text; `-TestBanner` shows the banner without the VPN being on.
- Limitation: games in exclusive fullscreen draw over the banner, so only the voice is heard. Borderless or windowed mode shows it.

## Game check

I want a script that checks if a game is run, ask me questions about the state of game play

### Decisions

- The problem: forgetting the VPN is on adds latency, which matters most in online fighting games. So the warning is for when the VPN is **on** while a game runs.
- A background watcher notices games starting, however they are launched.
- Games are detected by watching game folders.
- The warning is a banner over the game with a voice, rather than a Windows notification, because Windows holds notifications back while you play.

### Implemented: gamewatch.ps1

- Watches for programs starting from game folders: all Steam libraries, Epic Games installs and GOG installs, found automatically and re-read every 5 minutes.
- Ignores helper programs in game folders (crash reporters, launchers, anti-cheat, installers, updaters and similar).
- While a game runs, checks the VPN every 3 seconds. If it is on, runs `ismyvpnon.ps1 -Banner`, naming the game. The banner closes when the game closes or the VPN goes off. After Dismiss, it stays hidden until the game closes or the VPN goes off and on again.
- Optional `gamewatch.json` next to the script: extra `GameFolders`, extra `Exclude` names, and `IntervalSeconds`.
- `-ListFolders` shows the watched folders.
- `-InstallStartup` / `-UninstallStartup` add or remove a shortcut that starts the watcher hidden at sign-in.
- `-Stop` stops a running watcher and any banner it is showing.
- `-ExportIcon` saves the app's eye icon as `ismyvpnon.ico` next to the script.
- Only one watcher runs at a time.
- Shows a tray icon while running (see [Tray icon](#tray-icon)).
- Starts `pwsh` with `-ExecutionPolicy Bypass`, so a strict execution policy can't block the watcher or the banner.

## Install

### Implemented: install.ps1

- One-line install from any PowerShell window, including Windows PowerShell 5.1: `irm https://raw.githubusercontent.com/TheMasterPrawn/ismyvpnon/main/install.ps1 | iex`
- Checks for PowerShell 7 and offers to install it with winget.
- Downloads the scripts to `%LOCALAPPDATA%\ismyvpnon`, adds that folder to the user PATH (keeping the existing PATH entries and value type as they are), sets up start at sign-in and starts the watcher. Stops any watcher already running first.
- Saves the eye icon (`gamewatch -ExportIcon`) and uses it for the **Is my VPN on** Start menu shortcut and the sign-in shortcut.
- Running it again updates; `gamewatch.json` is kept. `-Uninstall` removes everything it added: the watcher, both shortcuts, the PATH entry and the files.
- The README is written for non-technical users. Straight after the install steps, it explains where to find the tray icon, what its colours mean, and what its menu does.
- `.gitignore` keeps the generated `ismyvpnon.ico` and personal `gamewatch.json` out of the repo.
- Tested: the one-liner from the README installs from GitHub in Windows PowerShell 5.1; re-running updates; uninstall leaves the user PATH exactly as it was.

## Tray icon

Is there a way of turning it on or off via the system tray?

Can we give it a fun icon like the eye of Sauron, and make the tray the same? Could the iris look like an Ethernet port, for a laugh?

### Implemented

- While running, gamewatch shows an original fiery eye in the system tray, and the same eye is the app's icon in the Start menu. Its pupil is an Ethernet (RJ45) socket. It's an eye rather than a V, so it isn't confused with Proton VPN's tray icon.
- The eye's colour shows the state: amber = watching, red = a game is running with the VPN on, grey = paused. Hovering shows the current state in words.
- The eye has a ring of flames, a glowing almond shape with a dark rim, and a darker round iris. The pupil is an RJ45 socket seen face-on: a square opening with the latch notch at the bottom and eight gold contacts along the top (silver when paused). The contacts only appear at 24 pixels and up; smaller sizes show the socket's outline.
- The eye is drawn in code, not stored as an image. The tray icon is drawn at the size Windows uses for the current display scaling. `gamewatch -ExportIcon` saves it as `ismyvpnon.ico` with sizes from 16 to 256 pixels.
- Right-click menu: **Watching for games** (untick to pause, tick to resume), **Show test banner**, **Start when I sign in** (adds or removes the startup shortcut), **Exit**.
- `-Stop` and **Exit** close the watcher gracefully through a named signal, so the tray icon and any banner go with it. Older watchers without the signal are closed by force.
- Starting a second copy shows a notification that it is already running, then exits.
- The installer adds an **Is my VPN on** Start menu shortcut to start it again after Exit; uninstall removes it.
- Pausing lasts until the watcher restarts.
- Tested: the tray menu works, and the Ethernet eye shows in the tray and the Start menu.

## Still to test

- With a real fighting game and the VPN on: the banner shows over the game in borderless mode, with no flicker when it appears or while it stays up. The tray eye turns red.
