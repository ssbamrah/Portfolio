# 04-time.ps1
# Step 4: the PDC emulator (dc01) takes its time from chrony on r2 (10.10.10.1).
# Domain members then follow dc01 automatically (NT5DS hierarchy). VMware Tools time sync is
# turned off inside the guest. Run as POLICE\Administrator. Safe to run again.

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $here) { $here = 'C:\build\dc01' }
. (Join-Path $here '00-config.ps1')
Assert-PolAdmin
Start-PolLog '04-time'

try {
    Wait-PolAD
    $pdc = (Get-ADDomain).PDCEmulator
    Write-Pol "PDC emulator: $pdc"
    if ($pdc -notlike "$($Pol.HostName).*") {
        Write-Warning "This server is not the PDC emulator. Only the PDC should use an external NTP source."
    }

    # VMware Tools periodic time sync off
    $tbox = Join-Path $env:ProgramFiles 'VMware\VMware Tools\VMwareToolboxCmd.exe'
    if (Test-Path $tbox) {
        & $tbox timesync disable | Out-Host
        Write-Pol "VMware Tools timesync: $(& $tbox timesync status)"
    }
    else {
        Write-Warning "VMwareToolboxCmd.exe not found. Check VMware Tools, then turn time sync off in the VM settings."
    }

    # 0x8 = client mode. /reliable:yes makes dc01 announce itself as a reliable time source.
    $peer = "/manualpeerlist:$($Pol.NtpServer),0x8"
    w32tm /config $peer /syncfromflags:manual /reliable:yes /update
    if ($LASTEXITCODE -ne 0) { throw "w32tm /config failed with exit code $LASTEXITCODE" }
    Write-Pol "w32time configured: peer $($Pol.NtpServer), reliable"

    Restart-Service w32time
    Start-Sleep -Seconds 3
    w32tm /resync /rediscover
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Resync failed. Check chrony on r2 (allow 10.10.10.0/24) and r2 rule F-05 (UDP 123). Then: w32tm /resync /rediscover"
    }

    Write-Pol 'Time source and status:'
    w32tm /query /source
    w32tm /query /status
    Write-Pol 'Offset samples from r2:'
    $target = "/computer:$($Pol.NtpServer)"
    w32tm /stripchart $target /samples:3 /dataonly
    Write-Pol 'Done. Next: 05-password-policy.ps1'
}
finally {
    Stop-PolLog
}
