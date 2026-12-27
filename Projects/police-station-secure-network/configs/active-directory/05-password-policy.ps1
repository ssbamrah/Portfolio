# 05-password-policy.ps1
# Step 5: domain password and lockout policy in the Default Domain Policy GPO:
#   minimum length 12, complexity on, history 24, max age 90 days, min age 1 day,
#   lockout after 5 bad attempts for 15 minutes (counter reset after 15 minutes).
# The script edits the GPO's security template in SYSVOL (GptTmpl.inf), bumps the GPO
# version so it applies, then also sets the same values on the domain object for immediate effect.
# Run BEFORE step 06 so new user passwords are checked against it. Run as POLICE\Administrator.
# Manual fallback (GPMC): Default Domain Policy > Computer Configuration > Policies >
#   Windows Settings > Security Settings > Account Policies > Password / Account Lockout Policy.

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '05-password-policy'

try {
    Wait-PolAD
    Import-Module GroupPolicy

    $policy = [ordered]@{
        MinimumPasswordLength = 12
        PasswordComplexity    = 1
        PasswordHistorySize   = 24
        MaximumPasswordAge    = 90
        MinimumPasswordAge    = 1
        LockoutBadCount       = 5
        ResetLockoutCount     = 15
        LockoutDuration       = 15
    }

    $ddpGuid = '31B2F340-016D-11D2-945F-00C04FB984F9'   # fixed GUID of the Default Domain Policy
    $gpoDir  = Join-Path $env:SystemRoot "SYSVOL\domain\Policies\{$ddpGuid}"
    $inf     = Join-Path $gpoDir 'MACHINE\Microsoft\Windows NT\SecEdit\GptTmpl.inf'
    $gptIni  = Join-Path $gpoDir 'GPT.INI'
    $gpcDn   = "CN={$ddpGuid},CN=Policies,CN=System,$($Pol.DomainDN)"

    if (-not (Test-Path $inf))    { throw "Not found: $inf. Is SYSVOL ready? (Get-SmbShare SYSVOL)" }
    if (-not (Test-Path $gptIni)) { throw "Not found: $gptIni" }

    # Backup of the GPO first
    $bk = Join-Path $PolRoot 'gpo-backup'
    New-Item -ItemType Directory -Force -Path $bk | Out-Null
    Backup-GPO -Guid $ddpGuid -Path $bk -Comment 'Before 05-password-policy.ps1' | Out-Null
    Write-Pol "Default Domain Policy backed up to $bk"

    # Edit [System Access] in GptTmpl.inf (the file is UTF-16 LE)
    $lines = New-Object 'System.Collections.Generic.List[string]'
    foreach ($l in (Get-Content -Path $inf)) { $lines.Add($l) }

    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim() -eq '[System Access]') { $start = $i; break }
    }
    if ($start -lt 0) {
        $lines.Add('[System Access]')
        $start = $lines.Count - 1
    }

    foreach ($key in $policy.Keys) {
        $value = $policy[$key]
        $end = $lines.Count
        for ($i = $start + 1; $i -lt $lines.Count; $i++) {
            if ($lines[$i].Trim().StartsWith('[')) { $end = $i; break }
        }
        $found = $false
        for ($i = $start + 1; $i -lt $end; $i++) {
            if ($lines[$i] -match "^\s*$key\s*=") {
                $lines[$i] = "$key = $value"
                $found = $true
                break
            }
        }
        if (-not $found) { $lines.Insert($end, "$key = $value") }
        Write-Pol "GptTmpl.inf: $key = $value"
    }
    Set-Content -Path $inf -Value $lines -Encoding Unicode

    # Bump the GPO version in GPT.INI and in AD (computer part = low 16 bits, so +1)
    $ini = @(Get-Content -Path $gptIni)
    $fileVer = 0
    foreach ($l in $ini) { if ($l -match '^\s*Version\s*=\s*(\d+)') { $fileVer = [int]$Matches[1] } }
    $adVer = [int](Get-ADObject -Identity $gpcDn -Properties versionNumber).versionNumber
    $newVer = [Math]::Max($fileVer, $adVer) + 1
    $ini2 = foreach ($l in $ini) { if ($l -match '^\s*Version\s*=') { "Version=$newVer" } else { $l } }
    Set-Content -Path $gptIni -Value $ini2 -Encoding ASCII
    Set-ADObject -Identity $gpcDn -Replace @{ versionNumber = $newVer }
    Write-Pol "GPO version raised from $([Math]::Max($fileVer, $adVer)) to $newVer"

    # Same values on the domain object right away (the GPO keeps them in place on every refresh)
    Set-ADDefaultDomainPasswordPolicy -Identity $Pol.DomainFqdn `
        -MinPasswordLength 12 -ComplexityEnabled $true -PasswordHistoryCount 24 `
        -MaxPasswordAge (New-TimeSpan -Days 90) -MinPasswordAge (New-TimeSpan -Days 1) `
        -LockoutThreshold 5 -LockoutDuration (New-TimeSpan -Minutes 15) `
        -LockoutObservationWindow (New-TimeSpan -Minutes 15) -ReversibleEncryptionEnabled $false

    gpupdate /target:computer /force | Out-Host
    Start-Sleep -Seconds 5

    $pp = Get-ADDefaultDomainPasswordPolicy
    $pp | Format-List MinPasswordLength, ComplexityEnabled, PasswordHistoryCount, MaxPasswordAge, MinPasswordAge, LockoutThreshold, LockoutDuration, LockoutObservationWindow | Out-Host
    if ($pp.MinPasswordLength -ne 12 -or -not $pp.ComplexityEnabled -or $pp.LockoutThreshold -ne 5 -or $pp.LockoutDuration.TotalMinutes -ne 15) {
        Write-Warning 'The effective policy does not match. Check the Default Domain Policy in GPMC (manual fallback above).'
    }
    else {
        Write-Pol 'Effective domain policy matches. Re-check after the next reboot with 12-verify.ps1.'
    }
    Write-Pol 'Done. Next: 06-ous-groups-users.ps1'
}
finally {
    Stop-PolLog
}
