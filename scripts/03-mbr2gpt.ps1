#requires -Version 5.1
<#
.SYNOPSIS
    MBR -> GPT conversion helper (mbr2gpt): validate first, then ask before an irreversible convert.
.DESCRIPTION
    - prints disk / partition layout
    - runs  mbr2gpt /validate /disk:<N> /allowFullOS   (read-only)
    - only if validation passes, asks you to type YES, then runs  mbr2gpt /convert /disk:<N> /allowFullOS
    - reminds you to change BIOS (UEFI only, CSM off, Secure Boot, Intel PTT) and reboot
    MUST run as Administrator. MAKE SURE YOU HAVE A 1 MiB MBR BACKUP + C: IMAGE FIRST.
#>
param(
    [int]$DiskNumber = 0,
    [string]$BackupDir
)
$ErrorActionPreference = 'Continue'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host 'ERROR: run this script as Administrator.'; exit 1 }
if (-not $BackupDir) { $BackupDir = Join-Path $PSScriptRoot 'pre-upgrade-backup' }

Write-Host '=== disk layout before ==='
Get-Disk -Number $DiskNumber | Select-Object Number, FriendlyName, PartitionStyle, @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}}, IsBoot, IsSystem | Format-List
Get-Partition -DiskNumber $DiskNumber | Sort-Object Offset | Select-Object PartitionNumber, DriveLetter, @{n='OffsetGB';e={[math]::Round($_.Offset/1GB,3)}}, @{n='SizeGB';e={[math]::Round($_.Size/1GB,3)}}, IsActive, IsBoot, IsSystem, Type | Format-Table -AutoSize

$backupFiles = @()
if (Test-Path -LiteralPath $BackupDir) { $backupFiles = @(Get-ChildItem -LiteralPath $BackupDir -Force -ErrorAction SilentlyContinue) }
if ($backupFiles.Count -eq 0) {
    Write-Host ('WARNING: backup folder is missing or empty: ' + $BackupDir)
    $ansB = Read-Host 'A 1 MiB MBR backup + C: image are strongly recommended first. Type YES to continue WITHOUT backup, anything else aborts'
    if ($ansB -cne 'YES') { Write-Host 'Aborted.'; exit 0 }
} else {
    Write-Host ('Backup folder content (' + $BackupDir + '), ' + $backupFiles.Count + ' item(s):')
    $backupFiles | ForEach-Object { '  {0,12:N0}  {1}' -f $(if ($_.PSIsContainer) { 0 } else { $_.Length }), $_.Name }
    $ans0 = Read-Host 'Have you made the 1 MiB MBR backup AND a C: partition image, and is BitLocker off? Type Y to continue'
    if ($ans0 -notmatch '^[Yy]') { Write-Host 'Aborted.'; exit 0 }
}

Write-Host ''
Write-Host '=== mbr2gpt /validate (read-only) ==='
& mbr2gpt.exe /validate "/disk:$DiskNumber" /allowFullOS
$vrc = $LASTEXITCODE
Write-Host ('validate exit code = ' + $vrc)
if ($vrc -ne 0) { Write-Host 'VALIDATE FAILED -> nothing changed. Fix the reported item and retry.'; exit 1 }

Write-Host ''
Write-Host 'VALIDATE PASSED. Type YES (exactly) to start the IRREVERSIBLE convert; anything else aborts.'
$ans = Read-Host 'Type YES'
if ($ans -cne 'YES') { Write-Host 'Aborted, nothing changed.'; exit 0 }

Write-Host '=== mbr2gpt /convert ==='
& mbr2gpt.exe /convert "/disk:$DiskNumber" /allowFullOS
$crc = $LASTEXITCODE
Write-Host ('convert exit code = ' + $crc)

Write-Host '=== disk layout after ==='
Get-Disk -Number $DiskNumber | Select-Object Number, FriendlyName, PartitionStyle, @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}}, IsBoot, IsSystem | Format-List
Get-Partition -DiskNumber $DiskNumber | Sort-Object Offset | Select-Object PartitionNumber, DriveLetter, @{n='OffsetGB';e={[math]::Round($_.Offset/1GB,3)}}, @{n='SizeGB';e={[math]::Round($_.Size/1GB,3)}}, IsActive, IsBoot, IsSystem, GptType | Format-Table -AutoSize

if ($crc -eq 0) {
    Write-Host ''
    Write-Host 'CONVERT OK. DO NOT boot Windows yet without changing BIOS:'
    Write-Host '  1) Reboot and press Del/F2 to enter BIOS'
    Write-Host '  2) CSM Support = Disabled / Boot Mode = UEFI Only'
    Write-Host '  3) Secure Boot = Enabled (if greyed: Key Management -> Restore Factory Keys)'
    Write-Host '  4) TPM / Intel PTT = Enabled'
    Write-Host '  5) Boot order: Windows Boot Manager first; save (F10) and boot Windows'
    Write-Host 'After booting: msinfo32 -> BIOS mode UEFI, Secure Boot State On; tpm.msc -> Ready 2.0'
} else {
    Write-Host 'CONVERT FAILED. Do not reboot blindly; check the mbr2gpt output above and restore backups if needed.'
}
