# 07-gpo.ps1
# Step 7: two GPOs.
#   "Pol - Windows Firewall On"      linked to the domain root: firewall on in all three profiles,
#                                   inbound blocked unless a rule allows it, outbound allowed,
#                                   dropped packets logged. Local rules still merge, so Ansible
#                                   (and the AD/DNS rules the roles added) keep working.
#   "Pol - for01 Block USB Storage"  linked to OU Forensics: deny all removable storage classes,
#                                   USBSTOR driver disabled, AutoRun off.
# The password/lockout policy lives in the Default Domain Policy (step 05).
# Run as POLICE\Administrator after step 06. Safe to run again.

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '07-gpo'

function Get-PolGpo {
    param([string]$Name, [string]$Comment)
    $g = Get-GPO -Name $Name -ErrorAction SilentlyContinue
    if ($g) { Write-Pol "GPO exists: $Name"; return $g }
    $g = New-GPO -Name $Name -Comment $Comment
    Write-Pol "GPO created: $Name"
    return $g
}

function Set-PolLink {
    param([string]$Name, [string]$Target)
    $links = @((Get-GPInheritance -Target $Target).GpoLinks | ForEach-Object { $_.DisplayName })
    if ($links -contains $Name) { Write-Pol "Link exists: $Name -> $Target"; return }
    New-GPLink -Name $Name -Target $Target -LinkEnabled Yes | Out-Null
    Write-Pol "Linked: $Name -> $Target"
}

function Set-PolReg {
    param([string]$Gpo, [string]$Key, [string]$Value, [string]$Type, $Data)
    Set-GPRegistryValue -Name $Gpo -Key $Key -ValueName $Value -Type $Type -Value $Data | Out-Null
    Write-Pol "  $Key\$Value = $Data"
}

try {
    Wait-PolAD
    Import-Module GroupPolicy

    # Windows Firewall
    $fw = 'Pol - Windows Firewall On'
    Get-PolGpo -Name $fw -Comment 'Windows Firewall on, inbound block by default, log drops. Port rules come from Ansible.' | Out-Null
    $base = 'HKLM\SOFTWARE\Policies\Microsoft\WindowsFirewall'
    foreach ($prof in @('DomainProfile', 'PrivateProfile', 'PublicProfile')) {
        $k = "$base\$prof"
        Set-PolReg -Gpo $fw -Key $k -Value 'EnableFirewall'        -Type DWord -Data 1
        Set-PolReg -Gpo $fw -Key $k -Value 'DefaultInboundAction'  -Type DWord -Data 1   # 1 = block
        Set-PolReg -Gpo $fw -Key $k -Value 'DefaultOutboundAction' -Type DWord -Data 0   # 0 = allow
        $lk = "$k\Logging"
        Set-PolReg -Gpo $fw -Key $lk -Value 'LogDroppedPackets'        -Type DWord -Data 1
        Set-PolReg -Gpo $fw -Key $lk -Value 'LogSuccessfulConnections' -Type DWord -Data 0
        Set-PolReg -Gpo $fw -Key $lk -Value 'LogFileSize'              -Type DWord -Data 16384
        Set-PolReg -Gpo $fw -Key $lk -Value 'LogFilePath'              -Type ExpandString -Data '%systemroot%\system32\LogFiles\Firewall\pfirewall.log'
    }
    Set-PolLink -Name $fw -Target $Pol.DomainDN

    # USB storage block for for01
    $usb = 'Pol - for01 Block USB Storage'
    Get-PolGpo -Name $usb -Comment 'for01 (SECURE): no removable storage. Evidence arrives from case01 and leaves to vault01 only.' | Out-Null
    # Computer Configuration > Administrative Templates > System > Removable Storage Access >
    # "All Removable Storage classes: Deny all access"
    Set-PolReg -Gpo $usb -Key 'HKLM\SOFTWARE\Policies\Microsoft\Windows\RemovableStorageDevices' -Value 'Deny_All' -Type DWord -Data 1
    # AutoRun off for all drive types
    Set-PolReg -Gpo $usb -Key 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Value 'NoDriveTypeAutoRun' -Type DWord -Data 255
    # Group Policy Preference: USB mass storage driver disabled (Start = 4)
    $usbKey = 'HKLM\SYSTEM\CurrentControlSet\Services\USBSTOR'
    $pref = Get-GPPrefRegistryValue -Name $usb -Context Computer -Key $usbKey -ValueName 'Start' -ErrorAction SilentlyContinue
    if ($pref) {
        Write-Pol "  Preference exists: $usbKey\Start"
    }
    else {
        Set-GPPrefRegistryValue -Name $usb -Context Computer -Action Update -Key $usbKey -ValueName 'Start' -Type DWord -Value 4 | Out-Null
        Write-Pol "  Preference added: $usbKey\Start = 4"
    }
    Set-PolLink -Name $usb -Target $PolOU.Forensics

    # Where is for01?
    $c = Get-ADComputer -Filter "Name -eq 'for01'"
    if (-not $c) {
        Write-Warning 'for01 is not joined yet. Join it straight into the Forensics OU (on for01):'
        Write-Host "  Add-Computer -DomainName $($Pol.DomainFqdn) -OUPath `"$($PolOU.Forensics)`" -Credential $($Pol.NetBios)\adm-admin3 -Restart"
    }
    elseif ($c.DistinguishedName -notlike "*,$($PolOU.Forensics)") {
        Write-Warning "for01 is in $($c.DistinguishedName), so the USB GPO does not apply. Move it:"
        Write-Host "  Move-ADObject -Identity `"$($c.DistinguishedName)`" -TargetPath `"$($PolOU.Forensics)`""
        Write-Host '  then on for01: gpupdate /force and reboot'
    }
    else {
        Write-Pol 'for01 is in the Forensics OU.'
    }

    gpupdate /target:computer /force | Out-Host
    Write-Pol 'GPO links on the domain root:'
    (Get-GPInheritance -Target $Pol.DomainDN).GpoLinks | Format-Table DisplayName, Enabled, Order -AutoSize | Out-Host
    Write-Pol 'GPO links on OU Forensics:'
    (Get-GPInheritance -Target $PolOU.Forensics).GpoLinks | Format-Table DisplayName, Enabled, Order -AutoSize | Out-Host
    Write-Pol 'Done. Next: 08-winrm-https.ps1'
}
finally {
    Stop-PolLog
}
