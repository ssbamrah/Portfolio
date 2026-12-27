# 08-winrm-https.ps1
# Step 8: WinRM over HTTPS (TCP 5986) for Ansible on mgmt01.
# Certificate choice, in this order:
#   1. -Thumbprint, if given
#   2. a valid certificate for this host issued by Police-CA (after step 10)
#   3. the temporary self-signed certificate made by an earlier run
#   4. a new temporary self-signed certificate
# Step 10 calls the same listener function again and deletes the self-signed certificate,
# because AD would also offer any Server Authentication certificate for this host on LDAPS.
# Inbound 5986 is allowed from mgmt01 (10.10.80.10) only. This one bootstrap rule is made by
# hand so Ansible can connect; every later Windows Firewall rule comes from Ansible.
# The script does not depend on dc01 and can be reused on for01.
# Usage: .\08-winrm-https.ps1 [-Thumbprint <thumbprint>]
param(
    [string]$Thumbprint
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '08-winrm-https'

try {
    $fqdn = Get-PolFqdn
    $short = $fqdn.Split('.')[0]
    Write-Pol "Host FQDN: $fqdn"

    Set-Service -Name WinRM -StartupType Automatic
    Start-Service -Name WinRM
    Set-Item -Path WSMan:\localhost\Service\Auth\Basic -Value $false
    Set-Item -Path WSMan:\localhost\Service\AllowUnencrypted -Value $false
    Write-Pol 'WinRM service running; Basic auth off; unencrypted traffic refused'

    # Pick the certificate
    $cert = $null
    if ($Thumbprint) {
        $cert = Get-Item -Path ("Cert:\LocalMachine\My\" + $Thumbprint.Replace(' ', ''))
    }
    else {
        $cands = @(Get-ChildItem Cert:\LocalMachine\My | Where-Object {
            $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date) -and
            (@($_.EnhancedKeyUsageList | Where-Object { $_.ObjectId -eq '1.3.6.1.5.5.7.3.1' }).Count -gt 0) -and
            (@($_.DnsNameList | ForEach-Object { $_.Unicode.ToLower() }) -contains $fqdn)
        })
        $cert = $cands | Where-Object { $_.Issuer -match ('CN=' + [regex]::Escape($Pol.CaName)) } |
            Sort-Object NotAfter -Descending | Select-Object -First 1
        if ($cert) {
            Write-Pol "Using the $($Pol.CaName) certificate $($cert.Thumbprint)"
        }
        else {
            $cert = $cands | Where-Object { $_.FriendlyName -eq $Pol.SelfSignedName } | Select-Object -First 1
            if ($cert) {
                Write-Pol "Using the existing temporary self-signed certificate $($cert.Thumbprint)"
            }
            else {
                $cert = New-SelfSignedCertificate -DnsName $fqdn, $short -CertStoreLocation 'Cert:\LocalMachine\My' `
                    -FriendlyName $Pol.SelfSignedName -NotAfter (Get-Date).AddYears(1) `
                    -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 -KeyExportPolicy NonExportable `
                    -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.1')
                Write-Pol "Created a temporary self-signed certificate $($cert.Thumbprint). Replace it in step 10."
            }
        }
    }

    Set-PolWinRmListener -Certificate $cert -HostFqdn $fqdn

    # Bootstrap firewall rule: 5986 from mgmt01 only
    $ruleName = 'Pol-WinRM-HTTPS-In-mgmt01'
    if (Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue) {
        Set-NetFirewallRule -Name $ruleName -RemoteAddress $Pol.MgmtIP -Enabled True
        Write-Pol "Firewall rule updated: $ruleName (TCP 5986 from $($Pol.MgmtIP))"
    }
    else {
        New-NetFirewallRule -Name $ruleName -DisplayName 'Pol WinRM HTTPS 5986 from mgmt01' `
            -Direction Inbound -Protocol TCP -LocalPort 5986 -RemoteAddress $Pol.MgmtIP `
            -Profile Any -Action Allow | Out-Null
        Write-Pol "Firewall rule created: $ruleName (TCP 5986 from $($Pol.MgmtIP))"
    }

    Write-Pol 'Listeners:'
    winrm enumerate winrm/config/listener
    $listen = Get-NetTCPConnection -LocalPort 5986 -State Listen -ErrorAction SilentlyContinue
    if ($listen) { Write-Pol 'TCP 5986 is listening' } else { Write-Warning 'TCP 5986 is not listening' }

    # Local HTTPS session test (skips the CA check because the certificate may be self-signed)
    try {
        $so = New-PSSessionOption -SkipCACheck -SkipCNCheck -SkipRevocationCheck
        $r = Invoke-Command -ComputerName $fqdn -UseSSL -Port 5986 -SessionOption $so -ScriptBlock { $env:COMPUTERNAME }
        Write-Pol "Local WinRM HTTPS test answered: $r"
    }
    catch {
        Write-Warning "Local WinRM HTTPS test failed: $($_.Exception.Message)"
    }

    # Matches the Ansible group variables for Windows hosts on mgmt01
    Write-Pol "Ansible on mgmt01 (group_vars/windows.yml): ansible_host $fqdn, user POLICE\svc-ansible, port 5986, https, ntlm"
    if ($cert.FriendlyName -eq $Pol.SelfSignedName) {
        Write-Warning 'The listener uses the temporary self-signed certificate. Until step 10, mgmt01 needs this override in host_vars:'
        Write-Host '  ansible_winrm_server_cert_validation: ignore'
    }
    else {
        Write-Pol 'The listener uses a Police-CA certificate: windows.yml (validate + police-ca.crt) works as is.'
    }
    Write-Pol 'Done. Next: 09-ldaps-request.ps1'
}
finally {
    Stop-PolLog
}
