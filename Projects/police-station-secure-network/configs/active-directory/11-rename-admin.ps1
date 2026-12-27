# 11-rename-admin.ps1
# Step 11 (run last): rename the built-in domain Administrator (RID 500) so attackers cannot
# guess the account name. The account is found by its SID, not by name.
# Keep it as a break-glass account: long password in the password vault, daily work with adm- accounts.
# Run as POLICE\Administrator or an adm- account. After it, sign out and use the new name.
# Usage: .\11-rename-admin.ps1 [-NewName pol-breakglass]
param(
    [string]$NewName
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '11-rename-admin'

try {
    Wait-PolAD
    if (-not $NewName) { $NewName = $Pol.BreakGlassName }
    if ($NewName.Length -gt 20) { throw "'$NewName' is longer than 20 characters (sAMAccountName limit)." }
    if ($NewName -match '[\\/\[\]:;|=,+*?<>"@ ]') { throw "'$NewName' contains a character not allowed in a logon name." }
    if (Get-ADObject -Filter "SamAccountName -eq '$NewName'") {
        $same = Get-ADUser -Filter "SamAccountName -eq '$NewName'" -ErrorAction SilentlyContinue
        if (-not ($same -and $same.SID.Value.EndsWith('-500'))) { throw "An object named $NewName already exists." }
    }

    $sid = "$((Get-ADDomain).DomainSID.Value)-500"
    $adm = Get-ADUser -Identity $sid
    Write-Pol "Built-in administrator: $($adm.SamAccountName) ($($adm.DistinguishedName))"

    # Make sure a working adm- account is in Domain Admins before renaming
    $da = @(Get-ADGroupMember -Identity 'Domain Admins' | Where-Object { $_.SamAccountName -like 'adm-*' })
    if ($da.Count -eq 0) {
        Write-Warning 'No adm- account is in Domain Admins. Run step 06 first and test an adm- logon.'
    }

    if ($adm.SamAccountName -eq $NewName) {
        Write-Pol "Already renamed to $NewName"
    }
    else {
        Set-ADUser -Identity $adm -SamAccountName $NewName -UserPrincipalName "$NewName@$($Pol.DomainFqdn)" `
            -DisplayName $NewName -Description 'Built-in domain administrator (break-glass). Not for daily use.'
        Rename-ADObject -Identity $adm.DistinguishedName -NewName $NewName
        Write-Pol "Renamed to $NewName. Next logon: $($Pol.NetBios)\$NewName"
    }

    Get-ADUser -Identity $sid -Properties Description | Format-List SamAccountName, UserPrincipalName, DistinguishedName, Description | Out-Host
    Write-Pol 'Record the new name in the logbook and the password vault. Next: 12-verify.ps1'
}
finally {
    Stop-PolLog
}
