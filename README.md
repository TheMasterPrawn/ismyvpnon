# Is my VPN on?

Forgot your VPN was on, and now every online match feels laggy, perfect parry in SF Third Strike beyond your reach? This tool stops that happening.

When you start a game with your VPN connected, a big red banner appears over the game and a voice tells you:

> **"Your VPN is on, you lunatic!"**

Turn the VPN off and the banner disappears by itself. It's made with fighting games in mind, where a few extra milliseconds really matter, but it works for any game.

It works with Proton VPN and most other VPNs (WireGuard, OpenVPN, NordVPN, Mullvad, work VPNs, and VPNs set up in Windows).

## Install

Open **PowerShell** (press Start, type `PowerShell`, press Enter), paste this line and press Enter:

```powershell
irm https://raw.githubusercontent.com/TheMasterPrawn/ismyvpnon/main/install.ps1 | iex
```

That's it. The installer:

- checks you have PowerShell 7 and offers to install it if you don't
- puts the tool in `%LOCALAPPDATA%\ismyvpnon`
- starts it now, and every time you sign in to Windows
- adds **Is my VPN on** to the Start menu

To update, run the same line again. Your settings are kept.

**Needs:** Windows 10 or 11.

## After installing: the tray icon

While it's running, a glowing, fiery **eye** keeps watch from the system tray (look closely: its pupil is an Ethernet socket), next to the clock. The same eye is the app's icon in the Start menu.

**Can't see it?** Windows hides new tray icons at first. Click the **^** arrow next to the clock and it'll be there. To keep it always visible, drag it from there onto the taskbar, or turn it on in **Settings > Personalisation > Taskbar > Other system tray icons**.

The colour tells you what it's doing:

| Icon | Meaning |
| --- | --- |
| Amber eye | Watching for games. All good. |
| Red eye | You're playing with the VPN on. |
| Grey eye | Paused. It isn't watching. |

Hover over it to see what it's doing. **Right-click** it for the menu:

| Menu item | What it does |
| --- | --- |
| **Watching for games** | Untick to pause, tick to carry on. Useful when you *want* the VPN on while you play. |
| **Show test banner** | Shows the banner and plays the voice, so you know what to expect. |
| **Start when I sign in** | Untick if you'd rather start it yourself. |
| **Exit** | Closes it completely. |

**Turned it off with Exit?** Start it again from the Start menu: search for **Is my VPN on**. Pausing only lasts until it restarts, so it's always watching after you sign in.

## Try it

Right-click the tray icon and choose **Show test banner**. Or open a new **PowerShell 7** window (Start, type `pwsh`) and run:

```powershell
ismyvpnon -TestBanner
```

You'll see the banner and hear the voice, whether or not your VPN is on. Click **Dismiss** to close it.

## Using it

There's nothing to do. Once installed, it quietly watches for games starting from your **Steam**, **Epic Games** and **GOG** libraries. If one starts while your VPN is on, you get the banner and voice.

The banner goes away when you:

- turn the VPN off,
- close the game, or
- click **Dismiss**. It then stays away until you next start a game, or turn the VPN off and on again.

### Check your VPN yourself

In PowerShell 7:

```powershell
ismyvpnon             # shows whether the VPN is on, and which connection
ismyvpnon -Banner     # shows the banner if the VPN is on
```

### Use it with other programs

Put this in a shortcut or script before starting anything a VPN slows down:

```powershell
ismyvpnon -Banner -Message 'Tekken is starting. Turn the VPN off first.'
```

## Make it your own

| What | How |
| --- | --- |
| Say something else | `ismyvpnon -Banner -Say 'Turn it off, you absolute muppet'` |
| Use a different voice | `ismyvpnon -Banner -Voice Hazel` (British). Try `David` or `Zira` (American) |
| No sound, banner only | `ismyvpnon -Banner -Silent` |
| Change the banner text | `ismyvpnon -Banner -Message 'Your text here'` |

### Games installed somewhere else

If you have games outside Steam, Epic or GOG, tell the watcher where they are. Create a file called `gamewatch.json` in `%LOCALAPPDATA%\ismyvpnon`:

```json
{
    "GameFolders": [ "D:\\Games" ],
    "Exclude": [ "SomeTool" ],
    "IntervalSeconds": 3
}
```

- `GameFolders`: extra folders that contain games (one folder per game inside).
- `Exclude`: programs in those folders that aren't games.
- `IntervalSeconds`: how often to check (default 3).

To see which folders are watched, run `gamewatch -ListFolders`.

## Turn it off

The easiest way is the tray icon menu (see [above](#after-installing-the-tray-icon)). You can do the same from PowerShell 7:

| What | Tray menu | PowerShell 7 |
| --- | --- | --- |
| Pause for a while | Untick **Watching for games** | |
| Stop it for now | **Exit** | `gamewatch -Stop` |
| Start it again | Start menu: **Is my VPN on** | |
| Stop it starting at sign-in | Untick **Start when I sign in** | `gamewatch -UninstallStartup` |
| Start it at sign-in again | Tick **Start when I sign in** | `gamewatch -InstallStartup` |

### Uninstall

Paste this into PowerShell:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/TheMasterPrawn/ismyvpnon/main/install.ps1))) -Uninstall
```

It stops the watcher, removes it from sign-in and the Start menu, and deletes its files.

## Troubleshooting

**I can't see the banner over my game.**
Games in *exclusive fullscreen* draw over everything, so you'll only hear the voice. Set the game to **borderless** or **windowed fullscreen** in its display settings.

**My VPN isn't detected.**
Run `ismyvpnon` with the VPN on. Look at the `Interface` and `Description` it shows, then add a word from either one:

```powershell
ismyvpnon -Pattern 'MyVPN'
```

Then [open an issue](https://github.com/TheMasterPrawn/ismyvpnon/issues) with that name so it can be added for everyone.

**No voice.**
Check your volume and that Windows has a text-to-speech voice (Settings > Time & language > Speech). If speech isn't available, it plays a Windows warning sound instead.

**`ismyvpnon` isn't recognised.**
Open a new PowerShell 7 window after installing. It doesn't work in the older Windows PowerShell (the blue one); use PowerShell 7 (`pwsh`).

## How it works

- **ismyvpnon.ps1** asks Windows which network connection your internet traffic uses. If it's a VPN, the VPN is on. A VPN app that's open but not connected counts as off.
- **gamewatch.ps1** runs in the background, with just its tray icon showing, and notices programs starting from your game folders. While a game runs, it checks the VPN every few seconds and shows the banner if needed. It uses almost no CPU.

It's two plain PowerShell scripts: no services, no admin rights, and nothing sent anywhere.
