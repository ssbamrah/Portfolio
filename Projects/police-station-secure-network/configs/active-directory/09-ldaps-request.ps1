# 09-ldaps-request.ps1
# Step 9: create the LDAPS certificate request (CSR) for dc01. The private key is made here,
# in the machine store, and never leaves dc01 (not exportable).
# Request details:
#   Subject   CN=dc01.police.internal
#   SAN       DNS:dc01.police.internal, DNS:police.internal, DNS:dc01, IP:10.10.10.10
#   Key       RSA 3072 (Police-CA policy), SChannel provider, machine key set, not exportable
#   Usage     Digital Signature, Key Encipherment; EKU Server Authentication (1.3.6.1.5.5.7.3.1)
#   Hash      SHA-256
# Output: C:\build\dc01\pki\dc01.csr  -> sign it on mgmt01 with Police-CA,
#         bring back the signed certificate and ca.crt, then run step 10.
# This is the "key stays on dc01" route. The other route (mgmt01 makes the key and sends a PFX)
# needs no step 9: copy the PFX and ca.crt and run step 10 with -PfxFile. Use one route, not both.
# Usage: .\09-ldaps-request.ps1 [-Force]   (-Force makes a new key and request)
param(
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '09-ldaps-request'

try {
    $fqdn = Get-PolFqdn
    $short = $fqdn.Split('.')[0]
    $pki = Join-Path $PolRoot 'pki'
    New-Item -ItemType Directory -Force -Path $pki | Out-Null
    $infPath = Join-Path $pki "$short-ldaps.inf"
    $reqPath = Join-Path $pki "$short.req"
    $csrPath = Join-Path $pki "$short.csr"

    if ((Test-Path $csrPath) -and -not $Force) {
        Write-Warning "$csrPath already exists. Its private key is waiting in the machine store."
        Write-Warning 'Use that CSR, or run again with -Force to make a new key and request.'
        Get-Content -Path $csrPath | Out-Host
        return
    }

    # Single-quoted here-string so PowerShell leaves $Windows NT$ alone; tokens replaced below.
    $inf = @'
[Version]
Signature="$Windows NT$"

[NewRequest]
Subject = "CN=__FQDN__"
KeySpec = 1
KeyLength = 3072
HashAlgorithm = SHA256
Exportable = FALSE
MachineKeySet = TRUE
SMIME = FALSE
PrivateKeyArchive = FALSE
UserProtected = FALSE
UseExistingKeySet = FALSE
ProviderName = "Microsoft RSA SChannel Cryptographic Provider"
ProviderType = 12
RequestType = PKCS10
KeyUsage = 0xa0

[EnhancedKeyUsageExtension]
OID = 1.3.6.1.5.5.7.3.1

[Extensions]
2.5.29.17 = "{text}"
_continue_ = "dns=__FQDN__&"
_continue_ = "dns=__DOMAIN__&"
_continue_ = "dns=__SHORT__&"
_continue_ = "ipaddress=__IP__"
'@
    # CRLF line ends whatever way this file was copied in
    $inf = $inf -replace "`r?`n", "`r`n"
    $inf = $inf.Replace('__FQDN__', $fqdn).Replace('__DOMAIN__', $Pol.DomainFqdn).Replace('__SHORT__', $short).Replace('__IP__', $Pol.IPAddress)
    Set-Content -Path $infPath -Value $inf -Encoding ASCII
    Write-Pol "Request INF written: $infPath"

    if (Test-Path $reqPath) { Remove-Item -Path $reqPath -Force }
    certreq -new -q -f $infPath $reqPath
    if ($LASTEXITCODE -ne 0) { throw "certreq -new failed with exit code $LASTEXITCODE" }

    # certreq writes "NEW CERTIFICATE REQUEST"; write a copy with the standard PEM header for OpenSSL
    $pem = (Get-Content -Path $reqPath -Raw).Replace('NEW CERTIFICATE REQUEST', 'CERTIFICATE REQUEST')
    Set-Content -Path $csrPath -Value $pem.Trim() -Encoding ASCII
    Write-Pol "CSR written: $csrPath"
    certutil -dump $csrPath | Select-String -Pattern 'Subject:|CN=|DNS Name|IP Address|Server Authentication|Key Usage' | Out-Host

    Write-Pol 'Copy this CSR to mgmt01 (text below, or Ansible fetch):'
    Get-Content -Path $csrPath | Out-Host

    $san = "DNS:$fqdn,DNS:$short,DNS:$($Pol.DomainFqdn),IP:$($Pol.IPAddress)"
    $ez = 'sudo EASYRSA_PKI=/opt/police-ca/pki EASYRSA_VARS_FILE=/opt/police-ca/vars easyrsa'
    Write-Pol "On mgmt01 (Police-CA in /opt/police-ca; $fqdn must NOT be issued there already):"
    Write-Host "  $ez import-req /tmp/$short.csr $fqdn"
    Write-Host "  $ez --subject-alt-name=`"$san`" sign-req server $fqdn"
    Write-Host "  openssl x509 -in /opt/police-ca/pki/issued/$fqdn.crt -noout -subject -issuer -dates -ext subjectAltName,extendedKeyUsage"
    Write-Pol "Bring back /opt/police-ca/pki/issued/$fqdn.crt and /opt/police-ca/pki/ca.crt into $pki (same names), then run 10-ldaps-import.ps1."
}
finally {
    Stop-PolLog
}
