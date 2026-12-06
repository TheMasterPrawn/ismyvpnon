# ismyvpnon
Checks to see if my VPN is on when launching a game.

A VPN adds latency, which hurts most in online fighting games. These PowerShell 7 scripts for Windows warn you when a game is running with the VPN on.

## ismyvpnon.ps1

Checks whether your internet traffic is going through a VPN. It works with Proton VPN and other common VPN clients.

```powershell
./ismyvpnon.ps1               # shows the result
./ismyvpnon.ps1 -Quiet        # prints True or False
./ismyvpnon.ps1 -Banner       # if the VPN is on, shows a banner and says so out loud
./ismyvpnon.ps1 -TestBanner   # see what the banner looks like
```

The exit code is 0 when the VPN is on and 1 when it is off. If your VPN isn't detected, add its network adapter name with `-Pattern 'Name'`.

### The banner

With `-Banner`, a red **VPN IS ON** banner appears at the top of the screen, over other windows, and a voice says "Your VPN is on, you lunatic!" It closes when you click Dismiss (exit code 0) or turn the VPN off (exit code 1).

Change the banner's text with `-Message`, the spoken line with `-Say`, and the voice with `-Voice` (for example Hazel, David or Zira). Use `-Silent` for no sound.

Use it before starting any program the VPN slows down, for example in a launcher script:

```powershell
./ismyvpnon.ps1 -Banner -Message 'Tekken is starting. Turn the VPN off first.'
```

The banner shows over programs in windowed or borderless mode. A game in exclusive fullscreen draws over the banner, so you'll only hear the voice. Switch the game to borderless to see the banner.

## gamewatch.ps1

Runs in the background and watches your Steam, Epic Games and GOG game folders. When a game starts with the VPN on, it shows the banner from `ismyvpnon.ps1`, naming the game. The banner closes when you turn the VPN off or close the game. Keep both scripts in the same folder.

```powershell
./gamewatch.ps1                    # start watching (Ctrl+C to stop)
./gamewatch.ps1 -ListFolders       # show which game folders are watched
./gamewatch.ps1 -InstallStartup    # start watching whenever you sign in
./gamewatch.ps1 -Stop              # stop a running watcher
./gamewatch.ps1 -UninstallStartup  # stop starting at sign-in
```

To watch other folders or ignore a program, create `gamewatch.json` next to the script:

```json
{
    "GameFolders": [ "D:\\Games" ],
    "Exclude": [ "SomeTool" ],
    "IntervalSeconds": 3
}
```
