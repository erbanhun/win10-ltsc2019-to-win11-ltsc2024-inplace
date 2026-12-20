#requires -Version 5.1
<#
.SYNOPSIS
    Read-only pre-flight check for an in-place upgrade path to Windows 11 (POC).
.DESCRIPTION
    Prints OS build/edition, hardware, firmware type, Secure Boot, TPM, disk layout,
    volumes and BitLocker state. Does NOT change anything. Run in normal PowerShell.
#>
$ErrorActionPreference = 'Continue'

function Section([string]$t) { Write-Host ("`n=== " + $t + " ===") }

Section 'OS'
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$os = Get-CimInstance Win32_OperatingSystem
Write-Host ('Caption           : ' + $os.Caption)
Write-Host ('Build             : ' + $cv.CurrentBuild + '.' + $cv.UBR)
Write-Host ('DisplayVersion    : ' + $cv.DisplayVersion)
Write-Host ('EditionID         : ' + $cv.EditionID)
Write-Host ('Architecture      : ' + $os.OSArchitecture)

Section 'Hardware'
Get-CimInstance Win32_Processor | ForEach-Object { Write-Host ('CPU   : {0}  ({1}C/{2}T)' -f $_.Name.Trim(), $_.NumberOfCores, $_.NumberOfLogicalProcessors) }
Get-CimInstance Win32_ComputerSystem | ForEach-Object { Write-Host ('RAM   : {0:N1} GB   Model: {1} {2}' -f ($_.TotalPhysicalMemory / 1GB), $_.Manufacturer, $_.Model) }
Get-CimInstance Win32_VideoController | ForEach-Object { Write-Host ('GPU   : {0}  driver {1}' -f $_.Name, $_.DriverVersion) }
Get-CimInstance Win32_BIOS | ForEach-Object { Write-Host ('BIOS  : {0} {1}' -f $_.Manufacturer, $_.SMBIOSBIOSVersion) }

Section 'TPM / Firmware / Secure Boot'
$tpmLine = $null
try {
    $tpm = Get-CimInstance -Namespace root\cimv2\security\microsofttpm -ClassName Win32_Tpm -ErrorAction Stop
    if ($tpm) { $tpmLine = 'enabled={0} activated={1} spec={2}' -f $tpm.IsEnabled_InitialValue, $tpm.IsActivated_InitialValue, $tpm.SpecVersion }
} catch { }
if (-not $tpmLine) {
    try {
        $gt = Get-Tpm -ErrorAction Stop
        if ($gt -and ($null -ne $gt.TpmPresent)) { $tpmLine = 'present={0} ready={1} (Get-Tpm)' -f $gt.TpmPresent, $gt.TpmReady }
    } catch { }
}
if (-not $tpmLine) {
    $p = Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object { $_.Class -eq 'SecurityDevices' -or $_.FriendlyName -match 'Trusted Platform|TPM' } | Select-Object -First 1
    if ($p) { $tpmLine = $p.FriendlyName + ' [' + $p.Status + '] (PnP' + $(if ($p.Class) { ', class ' + $p.Class } else { '' }) + ')' }
}
if (-not $tpmLine) { $tpmLine = 'could not query (try an elevated PowerShell; also check BIOS TPM/PTT is enabled)' }
Write-Host ('TPM               : ' + $tpmLine)

$pt = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name PEFirmwareType -ErrorAction SilentlyContinue).PEFirmwareType
if (-not $pt) { $pt = $env:firmware_type }   # 'UEFI' or 'Legacy' fallback
Write-Host ('FirmwareType      : ' + $pt + '   (1/BIOS=Legacy, 2/UEFI=UEFI)')
$sb = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -Name UEFISecureBootEnabled -ErrorAction SilentlyContinue).UEFISecureBootEnabled
Write-Host ('SecureBootEnabled : ' + $sb)

Section 'Disk / Partitions'
Get-Disk | Select-Object Number, FriendlyName, PartitionStyle, @{n='SizeGB';e={[math]::Round($_.Size / 1GB, 1)}}, BusType, IsBoot, IsSystem, HealthStatus | Format-Table -AutoSize
Get-Partition | Sort-Object DiskNumber, Offset | Select-Object DiskNumber, PartitionNumber, DriveLetter, @{n='OffsetGB';e={[math]::Round($_.Offset / 1GB, 3)}}, @{n='SizeGB';e={[math]::Round($_.Size / 1GB, 3)}}, IsActive, IsBoot, IsSystem, Type | Format-Table -AutoSize

Section 'Volumes'
Get-Volume | Where-Object { $_.DriveLetter -or $_.FileSystem -eq 'FAT32' } | Select-Object DriveLetter, FileSystemLabel, FileSystem, @{n='SizeGB';e={[math]::Round($_.Size / 1GB, 1)}}, @{n='FreeGB';e={[math]::Round($_.SizeRemaining / 1GB, 2)}} | Format-Table -AutoSize

Section 'BitLocker'
try { Get-BitLockerVolume -ErrorAction Stop | Select-Object MountPoint, VolumeStatus, ProtectionStatus | Format-Table -AutoSize } catch { Write-Host ('BitLocker query failed: ' + $_.Exception.Message + '  (run as Administrator to read BitLocker state)') }

Section 'Activation (Windows products)'
Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationId='55c92734-d682-4d71-983e-d6ec3f16059f'" -ErrorAction SilentlyContinue |
    Select-Object Name, Description, LicenseStatus, GracePeriodRemaining, PartialProductKey | Format-List

Section 'Problem devices'
$bad = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'OK' -and $_.Status -ne 'Unknown' }
if ($bad) { $bad | Select-Object Class, FriendlyName, Status, InstanceId | Format-Table -AutoSize } else { 'none' }

Write-Host ''
Write-Host 'Read-only check finished. Nothing was changed.'
