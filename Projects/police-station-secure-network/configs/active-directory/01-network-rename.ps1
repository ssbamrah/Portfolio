# 01-network-rename.ps1
# Step 1: static IPv4 10.10.10.10/24, gateway 10.10.10.1, DNS 127.0.0.1, time zone, rename to dc01.
# Run as the local Administrator on the fresh Windows Server 2019 VM. Reboots at the end.
# Usage: .\01-network-rename.ps1 [-InterfaceAlias "Ethernet0"] [-NoReboot]
param(
    [string]$InterfaceAlias,
    [switch]$NoReboot
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '01-network-rename'
$needReboot = $false

try {
    # Pick the adapter. A domain controller must have exactly one NIC (VMnet11, INTERNAL).
    if ($InterfaceAlias) {
        $nic = Get-NetAdapter -Name $InterfaceAlias
    }
    else {
        $up = @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' })
        if ($up.Count -ne 1) {
            $up | Format-Table Name, InterfaceDescription, MacAddress, Status -AutoSize | Out-Host
            throw "Found $($up.Count) connected adapters. dc01 must have one NIC on VMnet11. Remove the temporary NAT adapter in VMware, or run again with -InterfaceAlias <name>."
        }
        $nic = $up[0]
    }
    $idx = $nic.ifIndex
    Write-Pol "Using adapter '$($nic.Name)' ($($nic.InterfaceDescription), MAC $($nic.MacAddress))"

    # Static IPv4: turn off DHCP, remove old addresses and default routes, add the new ones.
    Set-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv4 -Dhcp Disabled
    Get-NetIPAddress -InterfaceIndex $idx -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
    Get-NetRoute -InterfaceIndex $idx -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
    New-NetIPAddress -InterfaceIndex $idx -AddressFamily IPv4 -IPAddress $Pol.IPAddress `
        -PrefixLength $Pol.PrefixLength -DefaultGateway $Pol.Gateway | Out-Null
    Write-Pol "IPv4 set to $($Pol.IPAddress)/$($Pol.PrefixLength), gateway $($Pol.Gateway)"

    Set-DnsClientServerAddress -InterfaceIndex $idx -ServerAddresses $Pol.DnsClient
    Set-DnsClient -InterfaceIndex $idx -ConnectionSpecificSuffix $Pol.DomainFqdn -RegisterThisConnectionsAddress $true
    Write-Pol "DNS client set to $($Pol.DnsClient), suffix $($Pol.DomainFqdn)"

    Set-TimeZone -Id $Pol.TimeZone
    Write-Pol "Time zone set to $($Pol.TimeZone)"

    # Reachability of r2 (warning only: r2 may drop ping)
    if (Test-Connection -ComputerName $Pol.Gateway -Count 2 -Quiet) {
        Write-Pol "Gateway $($Pol.Gateway) answers ping"
    }
    else {
        Write-Warning "Gateway $($Pol.Gateway) does not answer ping. Check VMnet11, r2 vlan10 and the r2 firewall. Promotion does not need it."
    }

    # Rename
    if ($env:COMPUTERNAME -ne $Pol.HostName) {
        Rename-Computer -NewName $Pol.HostName -Force
        Write-Pol "Computer renamed from $env:COMPUTERNAME to $($Pol.HostName) (takes effect after reboot)"
        $needReboot = $true
    }
    else {
        Write-Pol "Computer name is already $($Pol.HostName)"
    }

    Get-NetIPConfiguration -InterfaceIndex $idx | Out-Host
}
finally {
    Stop-PolLog
}

if ($needReboot -and -not $NoReboot) {
    Write-Pol 'Rebooting in 10 seconds. After the reboot, log on as the local Administrator and run 02-install-promote.ps1.'
    Start-Sleep -Seconds 10
    Restart-Computer -Force
}
elseif ($needReboot) {
    Write-Pol 'Reboot needed before step 02 (Restart-Computer).'
}
else {
    Write-Pol 'Done. Next: 02-install-promote.ps1'
}
