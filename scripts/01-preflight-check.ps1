#requires -Version 5.1
<#
.SYNOPSIS
    Read-only pre-flight check for an in-place upgrade path to Windows 11 (POC).
.DESCRIPTION
    Prints OS build/edition, hardware, firmware type, Secure Boot, TPM, disk layout,
    volumes and BitLocker state. Does NOT change anything. Run in normal PowerShell.
#>
$ErrorActionPreference = 'Continue'

function Section([string]$t) { Write-Host ''; Write-Host ('=== ' + $t + ' ===') }

Section 'OS'
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$os = Get-CimInstance Win32_OperatingSystem
'Caption           : {0}' -f $os.Caption
'Build             : {0}.{1}' -f $cv.CurrentBuild, $cv.UBR
'DisplayVersion    : {0} (ReleaseId {1})' -f $cv.DisplayVersion, $cv.ReleaseId
'EditionID         : {0}' -f $cv.EditionID
'Architecture      : {0}' -f $os.OSArchitecture

Section 'Hardware'
Get-CimInstance Win32_Processor | ForEach-Object { 'CPU   : {0}  ({1}C/{2}T)' -f $_.Name.Trim(), $_.NumberOfCores, $_.NumberOfLogicalProcessors }
Get-CimInstance Win32_ComputerSystem | ForEach-Object { 'RAM   : {0:N1} GB   Model: {1} {2}' -f ($_.TotalPhysicalMemory / 1GB), $_.Manufacturer, $_.Model }
Get-CimInstance Win32_VideoController | ForEach-Object { 'GPU   : {0}  driver {1}' -f $_.Name, $_.DriverVersion }
Get-CimInstance Win32_BIOS | ForEach-Object { 'BIOS  : {0} {1}' -f $_.Manufacturer, $_.SMBIOSBIOSVersion }

Section 'TPM / Firmware / Secure Boot'
$tpm = Get-CimInstance -Namespace root\cimv2\security\microsofttpm -ClassName Win32_Tpm -ErrorAction SilentlyContinue
if ($tpm) { 'TPM  : enabled={0} activated={1} spec={2}' -f $tpm.IsEnabled_InitialValue, $tpm.IsActivated_InitialValue, $tpm.SpecVersion } else { 'TPM  : not found' }
$pt = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name PEFirmwareType -ErrorAction SilentlyContinue).PEFirmwareType
'PEFirmwareType    : {0}  (1=BIOS/Legacy, 2=UEFI)' -f $pt
$sb = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -Name UEFISecureBootEnabled -ErrorAction SilentlyContinue).UEFISecureBootEnabled
'SecureBootEnabled : {0}' -f $sb

Section 'Disk / Partitions'
Get-Disk | Select-Object Number, FriendlyName, PartitionStyle, @{n='SizeGB';e={[math]::Round($_.Size / 1GB, 1)}}, BusType, IsBoot, IsSystem, HealthStatus | Format-Table -AutoSize
Get-Partition | Sort-Object DiskNumber, Offset | Select-Object DiskNumber, PartitionNumber, DriveLetter, @{n='OffsetGB';e={[math]::Round($_.Offset / 1GB, 3)}}, @{n='SizeGB';e={[math]::Round($_.Size / 1GB, 3)}}, IsActive, IsBoot, IsSystem, Type | Format-Table -AutoSize

Section 'Volumes'
Get-Volume | Where-Object { $_.DriveLetter -or $_.FileSystem -eq 'FAT32' } | Select-Object DriveLetter, FileSystemLabel, FileSystem, @{n='SizeGB';e={[math]::Round($_.Size / 1GB, 1)}}, @{n='FreeGB';e={[math]::Round($_.SizeRemaining / 1GB, 2)}} | Format-Table -AutoSize

Section 'BitLocker'
try { Get-BitLockerVolume -ErrorAction Stop | Select-Object MountPoint, VolumeStatus, ProtectionStatus | Format-Table -AutoSize } catch { 'BitLocker query failed: ' + $_.Exception.Message }

Section 'Activation (Windows products)'
Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationId='55c92734-d682-4d71-983e-d6ec3f16059f'" -ErrorAction SilentlyContinue |
    Select-Object Name, Description, LicenseStatus, GracePeriodRemaining, PartialProductKey | Format-List

Section 'Problem devices'
$bad = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'OK' -and $_.Status -ne 'Unknown' }
if ($bad) { $bad | Select-Object Class, FriendlyName, Status, InstanceId | Format-Table -AutoSize } else { 'none' }

Write-Host ''
Write-Host 'Read-only check finished. Nothing was changed.'
