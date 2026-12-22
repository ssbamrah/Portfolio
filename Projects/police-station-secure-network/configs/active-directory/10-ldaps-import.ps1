# 10-ldaps-import.ps1
# Step 10: install the LDAPS certificate for dc01.police.internal issued by Police-CA on mgmt01.
# Two routes (use one):
#   CSR route (after step 9): copy dc01.police.internal.crt and ca.crt into C:\build\dc01\pki
#   PFX route (mgmt01 made the key): copy dc01.police.internal.pfx and ca.crt into C:\build\dc01\pki
#     and run with -PfxFile (or just leave the .pfx there); you are asked for the PFX password
# The script:
#   - trusts Police-CA on dc01 (LocalMachine\Root) and publishes it to AD, so every domain
#     member (for01, vault01) trusts it after its next policy refresh
#   - installs the certificate into LocalMachine\My (private key not exportable)
#   - moves the WinRM HTTPS listener to it and deletes the temporary self-signed certificate
#     (otherwise AD could keep offering that one on 636)
#   - tells AD DS to reload its certificate and tests LDAPS on 636
# Run as the built-in administrator (POLICE\Administrator, or POLICE\pol-breakglass after step 11):
# publishing to AD needs Enterprise Admins, and the adm- accounts are only Domain Admins.
# Usage: .\10-ldaps-import.ps1 [-CertFile <crt>] [-PfxFile <pfx>] [-CaFile <ca.crt>]
param(
    [string]$CertFile,
    [string]$PfxFile,
    [string]$CaFile
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '10-ldaps-import'

# easy-rsa .crt files can start with a text dump; keep only the first PEM block.
function Get-PolPemFile {
    param([string]$InPath, [string]$OutPath)
    if (-not (Test-Path $InPath)) { throw "Not found: $InPath" }
    $txt = Get-Content -Path $InPath -Raw
    $m = [regex]::Match($txt, '-----BEGIN CERTIFICATE-----[\s\S]+?-----END CERTIFICATE-----')
    if (-not $m.Success) { throw "No PEM certificate block in $InPath" }
    Set-Content -Path $OutPath -Value $m.Value -Encoding ASCII
    return $OutPath
}

# First existing file from a list of candidates
function Get-PolFirstFile {
    param([string[]]$Paths)
    foreach ($p in $Paths) { if ($p -and (Test-Path $p)) { return $p } }
    return $null
}

try {
    Wait-PolAD
    $fqdn = Get-PolFqdn
    $short = $fqdn.Split('.')[0]
    $pki = Join-Path $PolRoot 'pki'
    New-Item -ItemType Directory -Force -Path $pki | Out-Null

    if (-not $CaFile) { $CaFile = Get-PolFirstFile @((Join-Path $pki 'ca.crt'), (Join-Path $pki 'Police-CA.crt')) }
    if (-not $CaFile) { throw "Copy the CA certificate (ca.crt from mgmt01) to $pki first." }
    if (-not $PfxFile -and -not $CertFile) {
        $PfxFile = Get-PolFirstFile @((Join-Path $pki "$fqdn.pfx"), (Join-Path $pki "$short.pfx"))
    }
    if (-not $PfxFile -and -not $CertFile) {
        $CertFile = Get-PolFirstFile @((Join-Path $pki "$fqdn.crt"), (Join-Path $pki "$short.crt"))
    }
    if (-not $PfxFile -and -not $CertFile) {
        throw "No $fqdn.crt or $fqdn.pfx in $pki. Copy the certificate from mgmt01 first."
    }

    # CA certificate
    $caClean = Get-PolPemFile -InPath $CaFile -OutPath (Join-Path $pki 'Police-CA-clean.crt')
    $ca = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 -ArgumentList $caClean
    Write-Pol "CA certificate: $($ca.Subject)  thumbprint $($ca.Thumbprint)  valid to $($ca.NotAfter)"
    if ($ca.Subject -notmatch ('CN=' + [regex]::Escape($Pol.CaName))) {
        Write-Warning "CA subject does not contain CN=$($Pol.CaName). Check that you copied pki/ca.crt."
    }
    if (Test-Path ("Cert:\LocalMachine\Root\" + $ca.Thumbprint)) {
        Write-Pol 'Police-CA is already trusted on dc01'
    }
    else {
        Import-Certificate -FilePath $caClean -CertStoreLocation Cert:\LocalMachine\Root | Out-Null
        Write-Pol 'Police-CA added to LocalMachine\Root'
    }
    certutil -dspublish -f $caClean RootCA | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Warning 'certutil -dspublish failed (needs Enterprise Admins). Domain members will not trust Police-CA automatically.'
    }
    else {
        Write-Pol 'Police-CA published to AD (members pick it up at the next gpupdate)'
    }

    # dc01 certificate
    $installed = $null
    if ($PfxFile) {
        Write-Pol "PFX route: $PfxFile"
        $pfxPw = Read-Host -Prompt 'PFX export password (from mgmt01)' -AsSecureString
        $imported = @(Import-PfxCertificate -FilePath $PfxFile -CertStoreLocation Cert:\LocalMachine\My -Password $pfxPw)
        $installed = $imported | Where-Object { $_.HasPrivateKey } | Select-Object -First 1
        if (-not $installed) { throw 'The PFX holds no certificate with a private key.' }
        # A CA certificate in the PFX may also land in My; it does not belong there.
        foreach ($i in $imported) {
            if (-not $i.HasPrivateKey -and $i.Thumbprint -ne $installed.Thumbprint) {
                Remove-Item -Path ("Cert:\LocalMachine\My\" + $i.Thumbprint) -ErrorAction SilentlyContinue
            }
        }
        Write-Pol "Imported $($installed.Subject) (key not exportable). Delete $PfxFile after this step."
    }
    else {
        Write-Pol "CSR route: $CertFile"
        $dcClean = Get-PolPemFile -InPath $CertFile -OutPath (Join-Path $pki "$short-clean.crt")
        $leaf = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 -ArgumentList $dcClean
        Write-Pol "Certificate: $($leaf.Subject)  issuer $($leaf.Issuer)  valid to $($leaf.NotAfter)"
        $installed = Get-Item -Path ("Cert:\LocalMachine\My\" + $leaf.Thumbprint) -ErrorAction SilentlyContinue
        if ($installed -and $installed.HasPrivateKey) {
            Write-Pol 'Certificate already installed with its private key'
        }
        else {
            certreq -accept -machine -q $dcClean
            if ($LASTEXITCODE -ne 0) {
                throw 'certreq -accept failed. The certificate must be signed from the CSR made by step 9 on this dc01 (if you ran step 9 with -Force later, sign the new CSR).'
            }
            $installed = Get-Item -Path ("Cert:\LocalMachine\My\" + $leaf.Thumbprint)
            Write-Pol 'Certificate accepted into LocalMachine\My'
        }
    }
    if (-not $installed.HasPrivateKey) { throw 'The installed certificate has no private key.' }

    # Checks: SAN, EKU, chain (no revocation check here; LDAPS clients on Linux do not check it either)
    $dns = @($installed.DnsNameList | ForEach-Object { $_.Unicode.ToLower() })
    if ($dns -notcontains $fqdn) { throw "The certificate does not name $fqdn (names: $($dns -join ', ')). Re-issue it with the SAN listed in 09-ldaps-request.ps1." }
    Write-Pol "Names in the certificate: $($dns -join ', ')"
    $eku = @($installed.EnhancedKeyUsageList | ForEach-Object { $_.ObjectId })
    if ($eku -notcontains '1.3.6.1.5.5.7.3.1') { throw 'The certificate has no Server Authentication EKU. Issue it as easy-rsa type "server".' }
    $chain = New-Object System.Security.Cryptography.X509Certificates.X509Chain
    $chain.ChainPolicy.RevocationMode = [System.Security.Cryptography.X509Certificates.X509RevocationMode]::NoCheck
    if ($chain.Build($installed)) {
        Write-Pol 'Chain to Police-CA builds'
    }
    else {
        $chain.ChainStatus | Format-Table Status, StatusInformation -AutoSize | Out-Host
        throw 'The certificate chain does not build.'
    }

    # WinRM moves to the CA certificate; the self-signed one is deleted
    $wsListener = $null
    try { $wsListener = Get-WSManInstance -ResourceURI 'winrm/config/Listener' -SelectorSet @{ Address = '*'; Transport = 'HTTPS' } -ErrorAction Stop } catch { $wsListener = $null }
    if ($wsListener) {
        Set-PolWinRmListener -Certificate $installed -HostFqdn $fqdn
    }
    else {
        Write-Pol 'No WinRM HTTPS listener yet; step 08 will use this certificate when you run it.'
    }
    $old = @(Get-ChildItem Cert:\LocalMachine\My | Where-Object { $_.FriendlyName -eq $Pol.SelfSignedName })
    foreach ($o in $old) {
        Remove-Item -Path $o.PSPath -DeleteKey
        Write-Pol "Deleted the temporary self-signed certificate $($o.Thumbprint)"
    }

    # Ask AD DS to pick up the new certificate without a reboot (rootDSE renewServerCertificate)
    $logDir = Join-Path $PolRoot 'logs'
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    $ldf = Join-Path $pki 'renew-server-cert.ldf'
    $ldfText = @'
dn:
changetype: modify
add: renewServerCertificate
renewServerCertificate: 1
-

'@
    $ldfText = $ldfText -replace "`r?`n", "`r`n"
    Set-Content -Path $ldf -Value $ldfText -Encoding ASCII
    ldifde -i -f $ldf -j $logDir | Out-Host
    if ($LASTEXITCODE -ne 0) { Write-Warning 'ldifde failed. Reboot dc01 instead; AD DS loads the certificate at start.' }
    Start-Sleep -Seconds 5

    # LDAPS test
    try {
        $t = Test-PolLdaps -Server $fqdn -Port 636
        $t | Format-List | Out-Host
        if ($t.Issuer -match [regex]::Escape($Pol.CaName) -and $t.PolicyErrors -eq 'None') {
            Write-Pol 'LDAPS on 636 presents the Police-CA certificate and validates.'
        }
        else {
            Write-Warning 'LDAPS answers but not with a valid Police-CA certificate yet. Reboot dc01 and run 12-verify.ps1.'
        }
    }
    catch {
        Write-Warning "LDAPS test failed: $($_.Exception.Message). Reboot dc01 and run 12-verify.ps1."
    }

    Write-Pol 'Every LDAPS client (r2, case01, ws01, vault01, mgmt01) must trust Police-CA:'
    Write-Host '  sudo cp ca.crt /usr/local/share/ca-certificates/police-ca.crt'
    Write-Host '  sudo update-ca-certificates'
    Write-Pol 'Done. Next: 11-rename-admin.ps1 (last), then 12-verify.ps1'
}
finally {
    Stop-PolLog
}
