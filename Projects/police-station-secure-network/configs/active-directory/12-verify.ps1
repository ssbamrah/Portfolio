# 12-verify.ps1
# Step 12: read-only checks of the whole dc01 build. Prints PASS / WARN / FAIL per check.
# Run as any domain admin, after a reboot of dc01 for the full picture. Safe to run any time.

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '12-verify'

$results = New-Object System.Collections.Generic.List[object]

# A test returns @($ok, 'detail'). With -Warn a failure counts as WARN, not FAIL.
function Add-Check {
    param([string]$Name, [scriptblock]$Test, [switch]$Warn)
    try {
        $r = & $Test
        $ok = [bool]$r[0]
        $detail = [string]$r[1]
    }
    catch {
        $ok = $false
        $detail = $_.Exception.Message
    }
    $state = 'PASS'
    if (-not $ok) { if ($Warn) { $state = 'WARN' } else { $state = 'FAIL' } }
    $results.Add([pscustomobject]@{ State = $state; Check = $Name; Detail = $detail })
    $color = @{ PASS = 'Green'; WARN = 'Yellow'; FAIL = 'Red' }[$state]
    Write-Host ('{0,-4}  {1}  {2}' -f $state, $Name, $detail) -ForegroundColor $color
}

try {
    Wait-PolAD
    Import-Module DnsServer
    Import-Module GroupPolicy
    $zone = $Pol.DomainFqdn
    $fqdn = Get-PolFqdn

    # Host and AD
    Add-Check 'Computer name' { @(($env:COMPUTERNAME -eq $Pol.HostName), $env:COMPUTERNAME) }
    Add-Check 'Static IP' {
        $ip = Get-NetIPAddress -IPAddress $Pol.IPAddress -ErrorAction SilentlyContinue
        @(([bool]$ip -and $ip.PrefixOrigin -eq 'Manual'), "$($Pol.IPAddress) origin $($ip.PrefixOrigin)")
    }
    Add-Check 'DNS client' {
        $d = @(Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object { $_.ServerAddresses } | ForEach-Object { $_.ServerAddresses }) | Select-Object -Unique
        @(($d -contains '127.0.0.1' -or $d -contains $Pol.IPAddress), ($d -join ', '))
    }
    Add-Check 'AD domain' {
        $d = Get-ADDomain
        @(($d.DNSRoot -eq $zone -and $d.NetBIOSName -eq $Pol.NetBios), "$($d.DNSRoot) / $($d.NetBIOSName)")
    }
    Add-Check 'DC locator SRV record' {
        $r = @(Resolve-DnsName -Name "_ldap._tcp.dc._msdcs.$zone" -Type SRV -Server 127.0.0.1 -DnsOnly)
        $t = @($r | Where-Object { $_.Type -eq 'SRV' } | ForEach-Object { $_.NameTarget })
        @(($t.Count -gt 0), ($t -join ', '))
    }

    # DNS
    Add-Check 'Forwarder' {
        $f = Get-DnsServerForwarder
        $ips = @($f.IPAddress | ForEach-Object { $_.IPAddressToString })
        @(($ips -contains $Pol.DnsForwarder), "$($ips -join ', '); root hints $($f.UseRootHint)")
    }
    foreach ($net in $PolReverseZones) {
        $rz = Get-PolReverseZoneName $net
        Add-Check "Reverse zone $rz" { @([bool](Get-DnsServerZone -Name $rz -ErrorAction SilentlyContinue), $net) }
    }
    $hostList = @($PolStaticHosts)
    if ($Pol.AddOptionalHosts) { $hostList += $PolOptionalHosts }
    $hostList += @{ Name = $Pol.HostName; IP = $Pol.IPAddress }
    foreach ($h in $hostList) {
        $n = "$($h.Name).$zone"
        $ip = $h.IP
        Add-Check "A   $n" {
            $r = @(Resolve-DnsName -Name $n -Type A -Server 127.0.0.1 -DnsOnly | Where-Object { $_.Type -eq 'A' })
            $got = @($r | ForEach-Object { $_.IPAddress })
            @((($got -contains $ip) -and $got.Count -eq 1), ($got -join ', '))
        }
        Add-Check "PTR $ip" {
            $r = @(Resolve-DnsName -Name $ip -Type PTR -Server 127.0.0.1 -DnsOnly | Where-Object { $_.Type -eq 'PTR' })
            $got = @($r | ForEach-Object { $_.NameHost })
            @(($got -contains $n), ($got -join ', '))
        }
    }
    Add-Check 'Internet name via r2 and R1 (www.microsoft.com)' {
        $r = @(Resolve-DnsName -Name 'www.microsoft.com' -Server 127.0.0.1 -DnsOnly -QuickTimeout | Where-Object { $_.Type -eq 'A' -or $_.Type -eq 'CNAME' })
        @(($r.Count -gt 0), 'needs Unbound on r2, transit, and R1 dnsmasq')
    } -Warn

    # Time
    Add-Check 'Time source' {
        $src = (w32tm /query /source | Out-String).Trim()
        @(($src -match [regex]::Escape($Pol.NtpServer)), $src)
    }
    Add-Check 'Time sync status' {
        $st = w32tm /query /status | Out-String
        $li = ''
        if ($st -match 'Leap Indicator:\s*(.+)') { $li = $Matches[1].Trim() }
        $last = ''
        if ($st -match 'Last Successful Sync Time:\s*(.+)') { $last = $Matches[1].Trim() }
        @(($li -notmatch 'not synchronized' -and $last -and $last -notmatch 'unspecified'), "last sync $last; leap $li")
    } -Warn

    # Password policy
    Add-Check 'Password policy (effective)' {
        $p = Get-ADDefaultDomainPasswordPolicy
        $ok = $p.MinPasswordLength -ge 12 -and $p.ComplexityEnabled -and $p.LockoutThreshold -eq 5 -and $p.LockoutDuration.TotalMinutes -eq 15
        @($ok, "length $($p.MinPasswordLength), complexity $($p.ComplexityEnabled), lockout $($p.LockoutThreshold) for $($p.LockoutDuration.TotalMinutes) min")
    }
    Add-Check 'Password policy (in Default Domain Policy GPO)' {
        $x = Get-GPOReport -Guid '31B2F340-016D-11D2-945F-00C04FB984F9' -ReportType Xml
        $len = ''
        if ($x -match 'MinimumPasswordLength</\w+:Name>\s*<\w+:SettingNumber>(\d+)<') { $len = $Matches[1] }
        $lock = ''
        if ($x -match 'LockoutBadCount</\w+:Name>\s*<\w+:SettingNumber>(\d+)<') { $lock = $Matches[1] }
        @(($len -eq '12' -and $lock -eq '5'), "GPO length '$len', lockout '$lock' (check in GPMC if empty)")
    } -Warn

    # OUs, groups, accounts
    foreach ($key in $PolOUOrder) {
        $dn = $PolOU[$key]
        Add-Check "OU $key" { @([bool](Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'"), $dn) }
    }
    foreach ($g in $PolGroups) {
        $gn = $g.Name
        Add-Check "Group $gn" {
            $m = @(Get-ADGroupMember -Identity $gn | ForEach-Object { $_.SamAccountName })
            @($true, "$($m.Count) member(s): $($m -join ', ')")
        }
    }
    Add-Check 'Sample and adm- users enabled' {
        $want = @($PolPeople | ForEach-Object { $_.Sam }) + @($PolAdmins | ForEach-Object { $_.Sam })
        $bad = @()
        foreach ($w in $want) {
            $u = Get-ADUser -Filter "SamAccountName -eq '$w'"
            if (-not $u -or -not $u.Enabled) { $bad += $w }
        }
        @(($bad.Count -eq 0), "missing or disabled: $($bad -join ', ')")
    }
    foreach ($s in $PolServices) {
        $sn = $s.Sam
        Add-Check "Service account $sn" {
            $u = Get-ADUser -Identity $sn -Properties PasswordNeverExpires, Enabled
            @(($u.Enabled), "enabled $($u.Enabled), never expires $($u.PasswordNeverExpires)")
        }
    }

    # GPOs
    $rootLinks = @((Get-GPInheritance -Target $Pol.DomainDN).GpoLinks | ForEach-Object { $_.DisplayName })
    $forLinks = @((Get-GPInheritance -Target $PolOU.Forensics).GpoLinks | ForEach-Object { $_.DisplayName })
    Add-Check 'GPO firewall linked to domain' { @(($rootLinks -contains 'Pol - Windows Firewall On'), ($rootLinks -join ', ')) }
    Add-Check 'GPO USB block linked to OU Forensics' { @(($forLinks -contains 'Pol - for01 Block USB Storage'), ($forLinks -join ', ')) }
    Add-Check 'Firewall on (dc01, all profiles)' {
        $p = @(Get-NetFirewallProfile -PolicyStore ActiveStore)
        $off = @($p | Where-Object { -not $_.Enabled } | ForEach-Object { $_.Name })
        @(($off.Count -eq 0), "off: $($off -join ', ')")
    }
    Add-Check 'for01 in OU Forensics' {
        $c = Get-ADComputer -Filter "Name -eq 'for01'"
        if (-not $c) { return @($false, 'for01 not joined yet') }
        @(($c.DistinguishedName -like "*,$($PolOU.Forensics)"), $c.DistinguishedName)
    } -Warn

    # WinRM
    Add-Check 'WinRM HTTPS listener' {
        $l = Get-WSManInstance -ResourceURI 'winrm/config/Listener' -SelectorSet @{ Address = '*'; Transport = 'HTTPS' }
        @(([bool]$l), "port $($l.Port), cert $($l.CertificateThumbprint)")
    }
    Add-Check 'TCP 5986 listening' { @([bool](Get-NetTCPConnection -LocalPort 5986 -State Listen -ErrorAction SilentlyContinue), '') }
    Add-Check 'Firewall rule 5986 from mgmt01 only' {
        $r = Get-NetFirewallRule -Name 'Pol-WinRM-HTTPS-In-mgmt01'
        $a = ($r | Get-NetFirewallAddressFilter).RemoteAddress
        @(($r.Enabled -eq 'True' -and @($a) -contains $Pol.MgmtIP), "remote $($a -join ', ')")
    }

    # LDAPS
    Add-Check 'LDAPS 636 certificate' {
        $t = Test-PolLdaps -Server $fqdn -Port 636
        @(($t.Issuer -match [regex]::Escape($Pol.CaName) -and $t.PolicyErrors -eq 'None'), "subject $($t.Subject); issuer $($t.Issuer); errors $($t.PolicyErrors); to $($t.NotAfter)")
    } -Warn
    Add-Check 'No temporary self-signed certificate left' {
        $s = @(Get-ChildItem Cert:\LocalMachine\My | Where-Object { $_.FriendlyName -eq $Pol.SelfSignedName })
        @(($s.Count -eq 0), "$($s.Count) found (step 10 removes it)")
    } -Warn

    # Built-in administrator
    Add-Check 'Built-in Administrator renamed' {
        $a = Get-ADUser -Identity "$((Get-ADDomain).DomainSID.Value)-500"
        @(($a.SamAccountName -ne 'Administrator'), $a.SamAccountName)
    } -Warn

    $pass = @($results | Where-Object { $_.State -eq 'PASS' }).Count
    $warn = @($results | Where-Object { $_.State -eq 'WARN' }).Count
    $fail = @($results | Where-Object { $_.State -eq 'FAIL' }).Count
    Write-Host ''
    Write-Pol "Result: $pass PASS, $warn WARN, $fail FAIL"
    $csv = Join-Path (Join-Path $PolRoot 'logs') ('12-verify-{0}.csv' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $results | Export-Csv -Path $csv -NoTypeInformation
    Write-Pol "Saved to $csv"
}
finally {
    Stop-PolLog
}
