# 02-install-promote.ps1
# Step 2: install AD DS + DNS + GPMC and promote dc01 to the first DC of the new forest
# police.internal (NetBIOS POLICE). The server reboots by itself when the promotion ends.
# Run as the local Administrator after step 01 and its reboot.
# The local Administrator becomes POLICE\Administrator with the same password.
# Usage: .\02-install-promote.ps1            (prompts for the DSRM password)
param(
    [SecureString]$SafeModePassword
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '02-install-promote'

try {
    # Already a DC? (DomainRole 4 = backup DC, 5 = primary DC)
    $role = (Get-CimInstance Win32_ComputerSystem).DomainRole
    if ($role -ge 4) {
        Write-Pol 'This server is already a domain controller. Nothing to do. Next: 03-dns.ps1'
        Stop-PolLog
        return
    }

    # Pre-checks
    if ($env:COMPUTERNAME -ne $Pol.HostName) {
        throw "Computer name is $env:COMPUTERNAME, not $($Pol.HostName). Run step 01 and reboot first."
    }
    if (-not (Get-NetIPAddress -IPAddress $Pol.IPAddress -ErrorAction SilentlyContinue)) {
        throw "$($Pol.IPAddress) is not configured. Run step 01 first."
    }
    $up = @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' })
    if ($up.Count -ne 1) {
        throw "Found $($up.Count) connected adapters. Remove the temporary NAT adapter before promotion (a multihomed DC registers every address in DNS)."
    }

    Write-Pol 'Installing AD-Domain-Services, DNS and GPMC (a few minutes)...'
    $r = Install-WindowsFeature -Name AD-Domain-Services, DNS, GPMC -IncludeManagementTools
    if (-not $r.Success) { throw 'Install-WindowsFeature failed. See the output above.' }
    Write-Pol "Features installed. Restart needed: $($r.RestartNeeded)"

    Import-Module ADDSDeployment

    if (-not $SafeModePassword) {
        Write-Pol 'The DSRM password is used to boot AD into recovery mode. Store it in the password vault.'
        $SafeModePassword = Read-PolPassword 'DSRM (Safe Mode Administrator) password'
    }

    $forest = @{
        DomainName                    = $Pol.DomainFqdn
        DomainNetbiosName             = $Pol.NetBios
        ForestMode                    = 'WinThreshold'    # Windows Server 2016 level, the highest on 2019
        DomainMode                    = 'WinThreshold'
        InstallDns                    = $true
        CreateDnsDelegation           = $false
        DatabasePath                  = 'C:\Windows\NTDS'
        LogPath                       = 'C:\Windows\NTDS'
        SysvolPath                    = 'C:\Windows\SYSVOL'
        SafeModeAdministratorPassword = $SafeModePassword
        Force                         = $true
    }

    Write-Pol 'Running the prerequisite test...'
    $t = Test-ADDSForestInstallation @forest -WarningAction SilentlyContinue
    if ($t.Status -ne 'Success') {
        $t | Format-List | Out-Host
        throw 'Prerequisite test failed. Fix the error above and run again.'
    }
    Write-Pol 'Prerequisite test passed.'
}
catch {
    Stop-PolLog
    throw
}

Write-Pol "Promoting to the first DC of $($Pol.DomainFqdn). The server reboots when done."
Write-Pol "After the reboot log on as $($Pol.NetBios)\Administrator and run 03-dns.ps1."
Write-Pol 'Take a VMware snapshot of dc01 after that first logon.'
Stop-PolLog
Install-ADDSForest @forest
