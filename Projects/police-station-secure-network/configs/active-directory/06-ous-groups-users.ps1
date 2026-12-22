# 06-ous-groups-users.ps1
# Step 6: OUs, GG- security groups, sample staff users, adm- admin accounts, svc- service accounts.
# Passwords are read from prompts (or passed as SecureString parameters); nothing is hard-coded.
# Existing objects are kept as they are (their passwords are not changed). Safe to run again.
# Run as POLICE\Administrator after step 05.
# Usage: .\06-ous-groups-users.ps1 [-ChangeAtLogon]
#   -ChangeAtLogon  sample staff users must change their password at first logon
#                   (leave it off if you want to test LDAPS binds with them straight away)
param(
    [SecureString]$UserPassword,
    [SecureString]$AdminPassword,
    [SecureString]$SvcVpnPassword,
    [SecureString]$SvcAnsiblePassword,
    [switch]$ChangeAtLogon
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '06-ous-groups-users'

function Test-PolUser {
    param([string]$Sam)
    return [bool](Get-ADUser -Filter "SamAccountName -eq '$Sam'")
}

function New-PolUser {
    param(
        [string]$Sam, [string]$Cn, [string]$Given, [string]$Sur, [string]$Path,
        [SecureString]$Password, [string]$Description,
        [bool]$NeverExpires = $false, [bool]$MustChange = $false,
        [bool]$NotDelegated = $false, [bool]$CannotChange = $false
    )
    if (Test-PolUser $Sam) { Write-Pol "User exists (left unchanged): $Sam"; return }
    $display = $Given
    if ($Sur) { $display = "$Given $Sur" }
    $p = @{
        Name                  = $Cn
        SamAccountName        = $Sam
        UserPrincipalName     = "$Sam@$($Pol.DomainFqdn)"
        DisplayName           = $display
        Path                  = $Path
        AccountPassword       = $Password
        Enabled               = $true
        ChangePasswordAtLogon = $MustChange
        PasswordNeverExpires  = $NeverExpires
        AccountNotDelegated   = $NotDelegated
        CannotChangePassword  = $CannotChange
    }
    if ($Given)       { $p.GivenName = $Given }
    if ($Sur)         { $p.Surname = $Sur }
    if ($Description) { $p.Description = $Description }
    try {
        New-ADUser @p
    }
    catch {
        # If AD rejects the password, New-ADUser can leave a disabled account without a password.
        # Remove it so the next run creates it properly instead of skipping it.
        $half = Get-ADUser -Filter "SamAccountName -eq '$Sam'"
        if ($half) { Remove-ADUser -Identity $half -Confirm:$false }
        throw "Could not create $Sam : $($_.Exception.Message). If the password was refused, it must have 12+ characters, 3 of 4 character types, and must not contain the account name. Run the script again."
    }
    Write-Pol "User created: $Sam in $Path"
}

function Add-PolMember {
    param([string]$Group, [string]$Sam)
    $members = @(Get-ADGroupMember -Identity $Group | ForEach-Object { $_.SamAccountName })
    if ($members -contains $Sam) { Write-Pol "  $Sam already in $Group"; return }
    Add-ADGroupMember -Identity $Group -Members $Sam
    Write-Pol "  $Sam added to $Group"
}

try {
    Wait-PolAD
    $pp = Get-ADDefaultDomainPasswordPolicy
    if ($pp.MinPasswordLength -lt 12) {
        throw 'Minimum password length is below 12. Run 05-password-policy.ps1 first.'
    }

    # OUs
    foreach ($key in $PolOUOrder) {
        $dn = $PolOU[$key]
        if (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'") {
            Write-Pol "OU exists: $dn"
        }
        else {
            $name = ($dn -split ',')[0] -replace '^OU=', ''
            $parent = ($dn -split ',', 2)[1]
            New-ADOrganizationalUnit -Name $name -Path $parent -ProtectedFromAccidentalDeletion $true
            Write-Pol "OU created: $dn"
        }
    }

    # Groups
    foreach ($g in $PolGroups) {
        if (Get-ADGroup -Filter "SamAccountName -eq '$($g.Name)'") {
            Write-Pol "Group exists: $($g.Name)"
        }
        else {
            New-ADGroup -Name $g.Name -SamAccountName $g.Name -GroupScope Global -GroupCategory Security `
                -Path $PolOU.Groups -Description $g.Desc
            Write-Pol "Group created: $($g.Name)"
        }
    }

    # Sample staff users (one shared password, asked only if a user is missing)
    $missing = @($PolPeople | Where-Object { -not (Test-PolUser $_.Sam) })
    if ($missing.Count -gt 0 -and -not $UserPassword) {
        Write-Pol "$($missing.Count) sample staff user(s) to create. They all get the password you type now."
        $UserPassword = Read-PolPassword 'Password for the sample staff users'
    }
    foreach ($u in $PolPeople) {
        New-PolUser -Sam $u.Sam -Cn "$($u.Given) $($u.Sur)" -Given $u.Given -Sur $u.Sur `
            -Path $PolOU[$u.OU] -Password $UserPassword -MustChange $ChangeAtLogon.IsPresent `
            -Description 'Sample staff user (fictitious)'
        foreach ($grp in $u.Groups) { Add-PolMember -Group $grp -Sam $u.Sam }
    }

    # adm- accounts: one password per person unless -AdminPassword was given
    foreach ($a in $PolAdmins) {
        if (-not (Test-PolUser $a.Sam)) {
            $pw = $AdminPassword
            if (-not $pw) { $pw = Read-PolPassword "Password for $($a.Sam)" }
            New-PolUser -Sam $a.Sam -Cn $a.Sam -Given $a.Given -Path $PolOU.Admins -Password $pw `
                -NotDelegated $true -Description "Admin account of $($a.Given). Not for e-mail or browsing."
        }
        else { Write-Pol "User exists (left unchanged): $($a.Sam)" }
        Add-PolMember -Group 'GG-IT-Admins' -Sam $a.Sam
        if ($Pol.AdmInDomainAdmins) { Add-PolMember -Group 'Domain Admins' -Sam $a.Sam }
    }

    # Service accounts
    foreach ($s in $PolServices) {
        if (-not (Test-PolUser $s.Sam)) {
            $pw = $null
            if ($s.Sam -eq 'svc-vpn')     { $pw = $SvcVpnPassword }
            if ($s.Sam -eq 'svc-ansible') { $pw = $SvcAnsiblePassword }
            if (-not $pw) { $pw = Read-PolPassword "Password for $($s.Sam) (store it in Ansible Vault)" }
            New-PolUser -Sam $s.Sam -Cn $s.Sam -Given $s.Sam -Path $PolOU.ServiceAccounts -Password $pw `
                -NeverExpires $true -CannotChange $true -NotDelegated $true -Description $s.Desc
        }
        else { Write-Pol "User exists (left unchanged): $($s.Sam)" }
        Add-PolMember -Group 'GG-Service-Accounts' -Sam $s.Sam
        # svc-vpn stays in Domain Users only: authenticated users can read the directory,
        # which is all an LDAP bind account needs.
        # svc-ansible must be admin on dc01 to manage it over WinRM; on a DC that means
        # Domain Admins. Accepted risk, same as its sudo rights on the Linux hosts.
        if ($s.DomainAdmin) { Add-PolMember -Group 'Domain Admins' -Sam $s.Sam }
    }

    Write-Pol 'Summary:'
    foreach ($g in $PolGroups) {
        $m = @(Get-ADGroupMember -Identity $g.Name | ForEach-Object { $_.SamAccountName })
        Write-Host ('  {0,-20} {1}' -f $g.Name, ($m -join ', '))
    }
    $da = @(Get-ADGroupMember -Identity 'Domain Admins' | ForEach-Object { $_.SamAccountName })
    Write-Host ('  {0,-20} {1}' -f 'Domain Admins', ($da -join ', '))

    Write-Pol 'Join for01 straight into its OU (needed for the USB GPO), on for01:'
    Write-Host "  Add-Computer -DomainName $($Pol.DomainFqdn) -OUPath `"$($PolOU.Forensics)`" -Credential $($Pol.NetBios)\adm-admin3 -Restart"
    Write-Pol 'Done. Next: 07-gpo.ps1'
}
finally {
    Stop-PolLog
}
