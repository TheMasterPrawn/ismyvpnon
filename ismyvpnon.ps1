<#
.SYNOPSIS
    Checks whether a VPN is carrying your internet traffic, and can show a
    warning banner when it is.

.DESCRIPTION
    Asks Windows which network interface it would use to reach a public
    address, then checks whether that interface belongs to a VPN. This works
    for any VPN client rather than one product: Proton VPN, WireGuard,
    OpenVPN, NordVPN, Mullvad, corporate clients, and the VPN connections
    built into Windows.

    An interface counts as a VPN when its name or description matches one of
    the VPN patterns (see -Pattern), or when it is a connected Windows VPN
    connection.

    With -Banner, a red "VPN IS ON" banner appears at the top of the screen,
    over other windows, with a warning sound. It stays until you dismiss it
    or the VPN goes off. Use this before starting any program that the VPN
    slows down, such as an online game.

    Exit code: 0 when the VPN is on, 1 when it is off. With -Banner: 0 when
    you dismiss the banner, 1 when the VPN is (or goes) off.

.PARAMETER Target
    The public address used to find the internet route. Default 1.1.1.1.

.PARAMETER Pattern
    Extra regular expressions that identify your VPN's adapter, added to the
    built-in list. Use this if your VPN isn't detected.

.PARAMETER Quiet
    Print only True or False.

.PARAMETER AsObject
    Return the result as an object (VpnOn, Interface, Description, LocalIP)
    instead of text, for use by other scripts.

.PARAMETER Banner
    If the VPN is on, show the banner and play a sound. The script waits
    until the banner is dismissed or the VPN goes off.

.PARAMETER Message
    The banner's message. Default: "Turn the VPN off to avoid extra latency."

.PARAMETER Say
    What the banner says out loud when it appears, using Windows text to
    speech. Default: "Your VPN is on, you lunatic!"

.PARAMETER Voice
    Part of the name of the Windows voice to use, such as Hazel, David or Zira.
    Default: your Windows default voice.

.PARAMETER Silent
    Show the banner without speaking or playing a sound.

.PARAMETER IntervalSeconds
    With -Banner, how often to check whether the VPN has gone off. Default 3.

.PARAMETER TestBanner
    Show the banner as if the VPN were on, to see what it looks like.

.EXAMPLE
    ./ismyvpnon.ps1

.EXAMPLE
    ./ismyvpnon.ps1 -Quiet

.EXAMPLE
    ./ismyvpnon.ps1 -Banner -Message 'Tekken is starting. Turn the VPN off first.'

.EXAMPLE
    ./ismyvpnon.ps1 -Pattern 'MyCompany Tunnel'
#>
#Requires -Version 7
[CmdletBinding(DefaultParameterSetName = 'Text')]
param(
    [string]$Target = '1.1.1.1',
    [string[]]$Pattern = @(),

    [Parameter(ParameterSetName = 'Quiet')]
    [switch]$Quiet,

    [Parameter(ParameterSetName = 'Object')]
    [switch]$AsObject,

    [Parameter(ParameterSetName = 'Banner', Mandatory)]
    [switch]$Banner,

    [Parameter(ParameterSetName = 'Banner')]
    [Parameter(ParameterSetName = 'TestBanner')]
    [string]$Message = 'Turn the VPN off to avoid extra latency.',

    [Parameter(ParameterSetName = 'Banner')]
    [Parameter(ParameterSetName = 'TestBanner')]
    [string]$Say = 'Your VPN is on, you lunatic!',

    [Parameter(ParameterSetName = 'Banner')]
    [Parameter(ParameterSetName = 'TestBanner')]
    [string]$Voice,

    [Parameter(ParameterSetName = 'Banner')]
    [Parameter(ParameterSetName = 'TestBanner')]
    [switch]$Silent,

    [Parameter(ParameterSetName = 'Banner')]
    [ValidateRange(1, 60)]
    [int]$IntervalSeconds = 3,

    [Parameter(ParameterSetName = 'TestBanner', Mandatory)]
    [switch]$TestBanner
)

$ErrorActionPreference = 'Stop'

#region VPN check

# Adapter names and descriptions that VPN clients commonly use.
$vpnPatterns = @(
    'VPN'               # ProtonVPN, NordVPN, most products with VPN in the name
    'Proton'
    'WireGuard'
    'Wintun'            # driver used by WireGuard-based clients
    'TAP-Windows'       # OpenVPN TAP driver
    'OpenVPN'
    '\bTUN\b'
    'NordLynx'
    'Mullvad'
    'AnyConnect'        # Cisco
    'PANGP'             # Palo Alto GlobalProtect
    'Fortinet|FortiClient'
    'WAN Miniport'      # built-in Windows VPN
) + $Pattern

$vpnRegex = ($vpnPatterns | ForEach-Object { "(?:$_)" }) -join '|'

function Get-VpnState {
    # Which interface would traffic to the internet go out on?
    try {
        $route = Find-NetRoute -RemoteIPAddress $Target | Select-Object -First 1
    }
    catch {
        $route = $null
    }

    $interfaceAlias = $route.InterfaceAlias
    $description = $null
    $isVpn = $false

    if ($interfaceAlias) {
        $adapter = Get-NetAdapter -InterfaceIndex $route.InterfaceIndex -IncludeHidden -ErrorAction SilentlyContinue
        $description = $adapter.InterfaceDescription

        if ("$interfaceAlias`n$description" -match $vpnRegex) {
            $isVpn = $true
        }
        else {
            # VPN connections built into Windows (Settings > VPN) show up under their connection name.
            $windowsVpn = Get-VpnConnection -ErrorAction SilentlyContinue |
                Where-Object { $_.ConnectionStatus -eq 'Connected' -and $_.Name -eq $interfaceAlias }
            if ($windowsVpn) { $isVpn = $true }
        }
    }

    [pscustomobject]@{
        VpnOn       = $isVpn
        Interface   = $interfaceAlias
        Description = $description
        LocalIP     = $route.IPAddress
    }
}

#endregion

#region Banner

# Speak the -Say line; if speech isn't available, play a Windows sound file.
function Invoke-Alert {
    try {
        $script:speaker = New-Object -ComObject SAPI.SpVoice
        if ($Voice) {
            $match = @($script:speaker.GetVoices()) | Where-Object { $_.GetDescription() -like "*$Voice*" } |
                Select-Object -First 1
            if ($match) { try { $script:speaker.Voice = $match } catch {} }   # else keep the default voice
        }
        $null = $script:speaker.Speak($Say, 1)   # 1 = speak in the background
    }
    catch {
        $wav = Join-Path $env:WINDIR 'Media\Windows Exclamation.wav'
        if (Test-Path $wav) { [System.Media.SoundPlayer]::new($wav).Play() }
    }
}

function Show-VpnBanner($state) {
    Add-Type -AssemblyName PresentationFramework

    [xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="VPN is on" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="Manual" FontFamily="Segoe UI">
  <Border Background="#EEB00020" CornerRadius="10" Padding="28,16" BorderBrush="White" BorderThickness="2">
    <StackPanel MaxWidth="640">
      <TextBlock Text="VPN IS ON" FontSize="40" FontWeight="Bold" Foreground="White" HorizontalAlignment="Center"/>
      <TextBlock x:Name="Connection" FontSize="14" Foreground="White" Opacity="0.85"
                 HorizontalAlignment="Center" Margin="0,2,0,0"/>
      <TextBlock x:Name="Message" FontSize="17" Foreground="White" HorizontalAlignment="Center"
                 TextAlignment="Center" TextWrapping="Wrap" Margin="0,8,0,0"/>
      <Button x:Name="Dismiss" Content="Dismiss" HorizontalAlignment="Center" Margin="0,14,0,0"
              Padding="18,4" FontSize="14"/>
    </StackPanel>
  </Border>
</Window>
'@

    $window = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($xaml))
    $window.FindName('Connection').Text = "Connected through $($state.Interface)"
    $window.FindName('Message').Text = $Message
    $script:dismissed = $false
    $window.FindName('Dismiss').Add_Click({ $script:dismissed = $true })
    # Centre at the top of the main screen once its size is known.
    $window.Add_ContentRendered({
        $window.Left = ([System.Windows.SystemParameters]::PrimaryScreenWidth - $window.ActualWidth) / 2
        $window.Top = 40
    })

    $window.Show()
    if (-not $Silent) { Invoke-Alert }

    # Keep the banner drawing and clickable while checking the VPN now and then.
    $nextCheck = (Get-Date).AddSeconds($IntervalSeconds)
    while (-not $script:dismissed) {
        $frame = [System.Windows.Threading.DispatcherFrame]::new()
        $null = [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background,
            [Action]{ $frame.Continue = $false }.GetNewClosure())
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
        Start-Sleep -Milliseconds 50

        if (-not $TestBanner -and (Get-Date) -ge $nextCheck) {
            $state = Get-VpnState
            if (-not $state.VpnOn) { break }
            # Programs such as games can put themselves on top; take the top spot back.
            $window.Topmost = $false
            $window.Topmost = $true
            $nextCheck = (Get-Date).AddSeconds($IntervalSeconds)
        }
    }

    $window.Close()
    $state
}

#endregion

if ($TestBanner) {
    $state = [pscustomobject]@{ VpnOn = $true; Interface = 'Test VPN'; Description = $null; LocalIP = $null }
}
else {
    $state = Get-VpnState
}

if ($Quiet) {
    $state.VpnOn
}
elseif ($AsObject) {
    $state
}
elseif ($Banner -or $TestBanner) {
    if ($state.VpnOn) { $state = Show-VpnBanner $state }
}
else {
    # Formatted here: the exit below would otherwise cut off PowerShell's table output.
    $state | Format-List | Out-String | ForEach-Object Trim
}

exit ([int](-not $state.VpnOn))
