# 00-config.ps1
# Shared settings and helper functions for the dc01 build scripts.
# Every numbered script dot-sources this file, so keep it in the same folder (C:\build\dc01).
# Edit the values marked FILL IN or CHECK before you run step 01. Plain ASCII only.

# Folder that holds the scripts (falls back to C:\build\dc01 if pasted into a console)
$PolRoot = $PSScriptRoot
if (-not $PolRoot) { $PolRoot = 'C:\build\dc01' }

$Pol = @{
    # dc01 host and addressing (INTERNAL zone, VLAN 10, VMnet11)
    HostName       = 'dc01'
    IPAddress      = '10.10.10.10'
    PrefixLength   = 24
    Gateway        = '10.10.10.1'      # r2 SVI on vlan10
    DnsClient      = '127.0.0.1'       # dc01 uses its own DNS server
    TimeZone       = 'Eastern Standard Time'   # CHECK: Toronto

    # Active Directory
    DomainFqdn     = 'police.internal'
    NetBios        = 'POLICE'
    DomainDN       = 'DC=police,DC=internal'

    # Upstream services on r2
    DnsForwarder   = '10.10.10.1'      # Unbound on r2 (forwards to R1 dnsmasq on vlan88)
    NtpServer      = '10.10.10.1'      # chrony on r2 (syncs from R1 192.168.88.1)

    # Management
    MgmtIP         = '10.10.80.10'     # mgmt01, the only WinRM/Ansible source

    # PKI
    CaName         = 'Police-CA'       # CN of the easy-rsa CA on mgmt01
    SelfSignedName = 'Pol WinRM self-signed'   # friendly name of the temporary WinRM certificate

    # New name for the built-in Administrator (step 11). FILL IN. Max 20 characters.
    BreakGlassName = 'pol-breakglass'

    # Put the adm- accounts in Domain Admins as well as GG-IT-Admins
    AdmInDomainAdmins = $true

    # Also create A/PTR records for the optional hosts below (case01, mgmt01)
    AddOptionalHosts  = $true
}

# Reverse lookup zones (all /24). The first seven are the design zones.
# 192.168.88.0/24 (transit) is extra so r1 gets a PTR record; remove it if you do not want it.
$PolReverseZones = @(
    '10.10.10.0/24',    # INTERNAL
    '10.10.30.0/24',    # VOICE
    '10.10.40.0/24',    # SECURE
    '10.10.50.0/24',    # USERS
    '10.10.60.0/24',    # MONITORING
    '10.10.80.0/24',    # MGMT
    '172.16.20.0/24',   # DMZ
    '192.168.88.0/24'   # TRANSIT (extra)
)

# Static A records for hosts that are not domain members (they will not register themselves).
# r1 and r2 each have several addresses. r1 = 192.168.88.1 (transit, reachable from every PC 2
# zone; the Ansible inventory uses it too). r2 = 10.10.10.1 (its INTERNAL SVI, the one dc01 and
# LDAPS see); Ansible reaches r2 on 10.10.80.1 by IP, so this record does not affect it.
$PolStaticHosts = @(
    @{ Name = 'r1';        IP = '192.168.88.1' },
    @{ Name = 'r2';        IP = '10.10.10.1'   },
    @{ Name = 'portal01';  IP = '172.16.20.10' },
    @{ Name = 'pbx01';     IP = '10.10.30.10'  },
    @{ Name = 'monitor01'; IP = '10.10.60.10'  }
)

# Optional: Linux servers that are probably NOT joined to the domain but need a name
# (ws01 users open https://case01.police.internal; Ansible and SSH use mgmt01).
# Joined members (for01, vault01, ws01) register their own records.
$PolOptionalHosts = @(
    @{ Name = 'case01'; IP = '10.10.10.20' },
    @{ Name = 'mgmt01'; IP = '10.10.80.10' }
)

# OU layout
$PolOU = @{}
$PolOU.Root            = "OU=Police,$($Pol.DomainDN)"
$PolOU.Staff           = "OU=Staff,$($PolOU.Root)"
$PolOU.CyberCrime      = "OU=CyberCrime,$($PolOU.Staff)"
$PolOU.Station         = "OU=Station,$($PolOU.Staff)"
$PolOU.Admins          = "OU=Admins,$($PolOU.Root)"
$PolOU.ServiceAccounts = "OU=ServiceAccounts,$($PolOU.Root)"
$PolOU.Groups          = "OU=Groups,$($PolOU.Root)"
$PolOU.Hosts           = "OU=Hosts,$($PolOU.Root)"
$PolOU.Servers         = "OU=Servers,$($PolOU.Hosts)"
$PolOU.Workstations    = "OU=Workstations,$($PolOU.Hosts)"
$PolOU.Forensics       = "OU=Forensics,$($PolOU.Hosts)"
# Creation order (parents first)
$PolOUOrder = @('Root', 'Staff', 'CyberCrime', 'Station', 'Admins', 'ServiceAccounts',
               'Groups', 'Hosts', 'Servers', 'Workstations', 'Forensics')

# Security groups (global)
$PolGroups = @(
    @{ Name = 'GG-Analysts';       Desc = 'Cyber Crime Unit analysts: Case Viewer, evidence share, for01, VPN-ANALYST' },
    @{ Name = 'GG-Supervisors';    Desc = 'Cyber Crime Unit supervisors and evidence custodians; audit page' },
    @{ Name = 'GG-Youth-Cleared';  Desc = 'May see YCJA (youth) records; clearing the flag also needs GG-Supervisors' },
    @{ Name = 'GG-IT-Admins';      Desc = 'IT administrators (adm- accounts only); VPN-ADM to mgmt01' },
    @{ Name = 'GG-FrontDesk';      Desc = 'Station front desk: Station Records on ws01' },
    @{ Name = 'GG-Dispatch';       Desc = 'Station dispatch: calls for service board' },
    @{ Name = 'GG-Officers';       Desc = 'Station officers: Station Records and own calls for service' },
    @{ Name = 'GG-Service-Accounts'; Desc = 'Service accounts (svc-), for deny-logon user rights' }
)

# Sample named staff users (fictitious). All share one password typed at the prompt in step 06.
# OU is a key of $PolOU.
$PolPeople = @(
    @{ Sam = 'alex.chen';    Given = 'Alex';   Sur = 'Chen';   OU = 'CyberCrime'; Groups = @('GG-Analysts') },
    @{ Sam = 'priya.nair';   Given = 'Priya';  Sur = 'Nair';   OU = 'CyberCrime'; Groups = @('GG-Analysts', 'GG-Youth-Cleared') },
    @{ Sam = 'jordan.reid';  Given = 'Jordan'; Sur = 'Reid';   OU = 'CyberCrime'; Groups = @('GG-Analysts') },
    @{ Sam = 'maria.santos'; Given = 'Maria';  Sur = 'Santos'; OU = 'CyberCrime'; Groups = @('GG-Supervisors', 'GG-Youth-Cleared') },
    @{ Sam = 'david.okafor'; Given = 'David';  Sur = 'Okafor'; OU = 'CyberCrime'; Groups = @('GG-Supervisors') },
    @{ Sam = 'emma.white';   Given = 'Emma';   Sur = 'White';  OU = 'Station';    Groups = @('GG-FrontDesk') },
    @{ Sam = 'liam.brown';   Given = 'Liam';   Sur = 'Brown';  OU = 'Station';    Groups = @('GG-FrontDesk') },
    @{ Sam = 'noah.clark';   Given = 'Noah';   Sur = 'Clark';  OU = 'Station';    Groups = @('GG-Dispatch') },
    @{ Sam = 'olivia.hall';  Given = 'Olivia'; Sur = 'Hall';   OU = 'Station';    Groups = @('GG-Dispatch') },
    @{ Sam = 'ethan.young';  Given = 'Ethan';  Sur = 'Young';  OU = 'Station';    Groups = @('GG-Officers') },
    @{ Sam = 'sophia.king';  Given = 'Sophia'; Sur = 'King';   OU = 'Station';    Groups = @('GG-Officers') }
)

# Admin accounts (placeholder names). FILL IN the names. Each gets its own password prompt.
$PolAdmins = @(
    @{ Sam = 'adm-admin1'; Given = 'Admin1' },
    @{ Sam = 'adm-admin2';   Given = 'Admin2'   },
    @{ Sam = 'adm-admin3';  Given = 'Admin3'  },
    @{ Sam = 'adm-admin4';   Given = 'Admin4'   }
)

# Service accounts
$PolServices = @(
    @{ Sam = 'svc-vpn';     Desc = 'Read-only LDAPS bind for OpenVPN/PAM on r2 and the Case Viewer on case01'; DomainAdmin = $false },
    @{ Sam = 'svc-ansible'; Desc = 'Ansible on mgmt01 over WinRM HTTPS 5986; admin on Windows hosts (accepted risk)'; DomainAdmin = $true }
)


# Helper functions

function Write-Pol {
    param([string]$Message)
    Write-Host "[dc01] $Message" -ForegroundColor Cyan
}

function Assert-PolAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    if (-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this script from an elevated PowerShell (Run as administrator).'
    }
}

function Start-PolLog {
    param([string]$Name)
    $dir = Join-Path $PolRoot 'logs'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $file = Join-Path $dir ('{0}-{1}.log' -f $Name, (Get-Date -Format 'yyyyMMdd-HHmmss'))
    try { Start-Transcript -Path $file | Out-Null } catch { Write-Warning "Transcript not started: $($_.Exception.Message)" }
}

function Stop-PolLog {
    try { Stop-Transcript | Out-Null } catch { }
}

function ConvertFrom-PolSecure {
    param([Security.SecureString]$Secure)
    $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}

# Prompt twice for a password, check length 12+ and that both entries match.
function Read-PolPassword {
    param([string]$Label, [int]$MinLength = 12)
    while ($true) {
        $a = Read-Host -Prompt $Label -AsSecureString
        $b = Read-Host -Prompt "$Label (again)" -AsSecureString
        $pa = ConvertFrom-PolSecure $a
        $pb = ConvertFrom-PolSecure $b
        if ($pa -cne $pb) { Write-Warning 'The two entries differ. Try again.'; continue }
        if ($pa.Length -lt $MinLength) { Write-Warning "Use at least $MinLength characters."; continue }
        $pa = $null; $pb = $null
        return $a
    }
}

# Wait until Active Directory Web Services answers (needed right after the promotion reboot).
function Wait-PolAD {
    Import-Module ActiveDirectory
    for ($i = 1; $i -le 30; $i++) {
        try { Get-ADDomain -ErrorAction Stop | Out-Null; return }
        catch { Write-Pol "Waiting for Active Directory ($i/30)..."; Start-Sleep -Seconds 10 }
    }
    throw 'Active Directory did not answer after 5 minutes. Check the Directory Service event log.'
}

# '10.10.10.0/24' -> '10.10.10.in-addr.arpa'
function Get-PolReverseZoneName {
    param([string]$NetworkId)
    $o = (($NetworkId -split '/')[0]) -split '\.'
    return '{0}.{1}.{2}.in-addr.arpa' -f $o[2], $o[1], $o[0]
}

function Get-PolFqdn {
    $cs = Get-CimInstance Win32_ComputerSystem
    return ('{0}.{1}' -f $cs.DNSHostName, $cs.Domain).ToLower()
}

# Create or update the WinRM HTTPS listener (port 5986) with the given certificate.
function Set-PolWinRmListener {
    param([Parameter(Mandatory = $true)]$Certificate, [Parameter(Mandatory = $true)][string]$HostFqdn)
    $sel = @{ Address = '*'; Transport = 'HTTPS' }
    $current = $null
    try { $current = Get-WSManInstance -ResourceURI 'winrm/config/Listener' -SelectorSet $sel -ErrorAction Stop } catch { $current = $null }
    if ($current -and ([string]$current.CertificateThumbprint).Trim() -eq $Certificate.Thumbprint) {
        Write-Pol "WinRM HTTPS listener already uses certificate $($Certificate.Thumbprint)"
        return
    }
    if ($current) {
        Write-Pol 'Removing the old WinRM HTTPS listener'
        Remove-WSManInstance -ResourceURI 'winrm/config/Listener' -SelectorSet $sel
    }
    New-WSManInstance -ResourceURI 'winrm/config/Listener' -SelectorSet $sel -ValueSet @{ Hostname = $HostFqdn; CertificateThumbprint = $Certificate.Thumbprint } | Out-Null
    Write-Pol "WinRM HTTPS listener created for $HostFqdn with certificate $($Certificate.Thumbprint)"
}

# Open a TLS connection (LDAPS 636 by default) and return the certificate the server presents.
function Test-PolLdaps {
    param([string]$Server, [int]$Port = 636)
    $state = @{ Errors = 'not checked' }
    $cb = [System.Net.Security.RemoteCertificateValidationCallback]({
        param($s, $certificate, $chain, $policyErrors)
        $state.Errors = [string]$policyErrors
        return $true
    }.GetNewClosure())
    $tcp = New-Object System.Net.Sockets.TcpClient
    try {
        $tcp.Connect($Server, $Port)
        $ssl = New-Object -TypeName System.Net.Security.SslStream -ArgumentList @($tcp.GetStream(), $false, $cb)
        try {
            $ssl.AuthenticateAsClient($Server)
            $c = New-Object -TypeName System.Security.Cryptography.X509Certificates.X509Certificate2 -ArgumentList $ssl.RemoteCertificate
            return [pscustomobject]@{
                Subject      = $c.Subject
                Issuer       = $c.Issuer
                NotAfter     = $c.NotAfter
                Thumbprint   = $c.Thumbprint
                Protocol     = [string]$ssl.SslProtocol
                PolicyErrors = $state.Errors
            }
        }
        finally { $ssl.Dispose() }
    }
    finally { $tcp.Close() }
}
