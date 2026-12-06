#Requires -Version 7
<#
.SYNOPSIS
    Checks whether a VPN is carrying your internet traffic.

.DESCRIPTION
    Asks Windows which network interface it would use to reach a public
    address, then checks whether that interface belongs to a VPN. This works
    for any VPN client rather than one product: Proton VPN, WireGuard,
    OpenVPN, NordVPN, Mullvad, corporate clients, and the VPN connections
    built into Windows.

    An interface counts as a VPN when its name or description matches one of
    the VPN patterns (see -Pattern), or when it is a connected Windows VPN
    connection.

    Exit code: 0 when the VPN is on, 1 when it is off. Other scripts and game
    launchers can use this to decide what to do.

.PARAMETER Target
    The public address used to find the internet route. Default 1.1.1.1.

.PARAMETER Pattern
    Extra regular expressions that identify your VPN's adapter, added to the
    built-in list. Use this if your VPN isn't detected.

.PARAMETER Quiet
    Print only True or False.

.EXAMPLE
    ./ismyvpnon.ps1

.EXAMPLE
    ./ismyvpnon.ps1 -Quiet

.EXAMPLE
    ./ismyvpnon.ps1 -Pattern 'MyCompany Tunnel'
#>
[CmdletBinding()]
param(
    [string]$Target = '1.1.1.1',
    [string[]]$Pattern = @(),
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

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

if ($Quiet) {
    $isVpn
}
else {
    # Formatted here: the exit below would otherwise cut off PowerShell's table output.
    [pscustomobject]@{
        VpnOn       = $isVpn
        Interface   = $interfaceAlias
        Description = $description
        LocalIP     = $route.IPAddress
    } | Format-List | Out-String | ForEach-Object Trim
}

exit ([int](-not $isVpn))
