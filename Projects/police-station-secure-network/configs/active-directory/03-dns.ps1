# 03-dns.ps1
# Step 3: DNS forwarder to Unbound on r2, AD-integrated reverse zones, and A + PTR records
# for the hosts that are not domain members.
# Run as POLICE\Administrator after the promotion reboot. Safe to run again.

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '03-dns'

try {
    Wait-PolAD
    Import-Module DnsServer
    $zone = $Pol.DomainFqdn

    # Forwarder: everything not in our zones goes to Unbound on r2. Root hints are off because
    # only R1 reaches the internet; r2 forwards to R1.
    Set-DnsServerForwarder -IPAddress $Pol.DnsForwarder -UseRootHint $false
    Write-Pol "Forwarder set to $($Pol.DnsForwarder), root hints off"

    # Reverse zones (stored in AD, secure dynamic updates only)
    foreach ($net in $PolReverseZones) {
        $rz = Get-PolReverseZoneName $net
        if (Get-DnsServerZone -Name $rz -ErrorAction SilentlyContinue) {
            Write-Pol "Reverse zone exists: $rz"
        }
        else {
            Add-DnsServerPrimaryZone -NetworkId $net -ReplicationScope Domain -DynamicUpdate Secure
            Write-Pol "Reverse zone created: $rz ($net)"
        }
    }

    # A and PTR records
    $hostList = @($PolStaticHosts)
    if ($Pol.AddOptionalHosts) { $hostList += $PolOptionalHosts }

    foreach ($h in $hostList) {
        $fqdn = "$($h.Name).$zone"

        # A record: keep it if it already holds exactly this address, otherwise replace it.
        $existing = @(Get-DnsServerResourceRecord -ZoneName $zone -Name $h.Name -RRType A -ErrorAction SilentlyContinue)
        $ips = @($existing | ForEach-Object { $_.RecordData.IPv4Address.IPAddressToString })
        if ($existing.Count -eq 1 -and $ips[0] -eq $h.IP) {
            Write-Pol "A record ok: $fqdn -> $($h.IP)"
        }
        else {
            if ($existing.Count -gt 0) {
                $existing | Remove-DnsServerResourceRecord -ZoneName $zone -Force
                Write-Pol "Removed old A record(s) for $fqdn ($($ips -join ', '))"
            }
            Add-DnsServerResourceRecordA -ZoneName $zone -Name $h.Name -IPv4Address $h.IP
            Write-Pol "A record added: $fqdn -> $($h.IP)"
        }

        # PTR record in the matching reverse zone
        $o = $h.IP -split '\.'
        $rz = '{0}.{1}.{2}.in-addr.arpa' -f $o[2], $o[1], $o[0]
        if (-not (Get-DnsServerZone -Name $rz -ErrorAction SilentlyContinue)) {
            Write-Warning "No reverse zone $rz, so no PTR for $fqdn"
            continue
        }
        $want = "$fqdn."
        $ptr = @(Get-DnsServerResourceRecord -ZoneName $rz -Name $o[3] -RRType Ptr -ErrorAction SilentlyContinue)
        $names = @($ptr | ForEach-Object { $_.RecordData.PtrDomainName })
        if ($ptr.Count -eq 1 -and $names[0] -eq $want) {
            Write-Pol "PTR ok: $($h.IP) -> $want"
        }
        else {
            if ($ptr.Count -gt 0) { $ptr | Remove-DnsServerResourceRecord -ZoneName $rz -Force }
            Add-DnsServerResourceRecordPtr -ZoneName $rz -Name $o[3] -PtrDomainName $want
            Write-Pol "PTR added: $($h.IP) -> $want"
        }
    }

    # Let dc01 register its own PTR now that 10.10.10.in-addr.arpa exists
    ipconfig /registerdns | Out-Null
    Write-Pol 'dc01 asked to re-register its own A/PTR records (ipconfig /registerdns)'

    Write-Pol 'Forwarders:'
    Get-DnsServerForwarder | Format-List IPAddress, UseRootHint, Timeout | Out-Host
    Write-Pol 'Zones:'
    Get-DnsServerZone | Format-Table ZoneName, ZoneType, IsDsIntegrated, IsReverseLookupZone, DynamicUpdate -AutoSize | Out-Host
    Write-Pol 'Done. Next: 04-time.ps1'
}
finally {
    Stop-PolLog
}
