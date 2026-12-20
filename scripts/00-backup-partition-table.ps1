#requires -Version 5.1
<#
.SYNOPSIS
    Back up the raw first 1 MiB of a physical disk (MBR boot code + partition table) and dump layout.
.DESCRIPTION
    MUST run as Administrator. Read-only to the disk; writes only into -OutDir.
    Keep the .bin file off the system disk as well (USB stick / cloud), it is only 1 MB.
#>
param(
    [int]$DiskNumber = 0,
    [string]$OutDir = 'D:\pre-upgrade-backup'
)
$ErrorActionPreference = 'Stop'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host 'ERROR: run this script as Administrator.'; exit 1 }

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$binPath = Join-Path $OutDir ("disk{0}-MBR-first1MiB.bin" -f $DiskNumber)
$size = 1048576
$fs = [System.IO.File]::Open(('\\.\PhysicalDrive' + $DiskNumber), 'Open', 'Read', 'ReadWrite')
try {
    $buf = New-Object byte[] $size
    $read = $fs.Read($buf, 0, $size)
} finally { $fs.Close() }
[System.IO.File]::WriteAllBytes($binPath, $buf)

$sha = (Get-FileHash -LiteralPath $binPath -Algorithm SHA256).Hash
Write-Host ('saved : ' + $binPath + '  (' + $read + ' bytes)')
Write-Host ('sha256: ' + $sha)
Write-Host ('MBR signature at offset 510: {0:X2} {1:X2}  (55 AA = valid MBR)' -f $buf[510], $buf[511])

$layout = Join-Path $OutDir ("disk{0}-layout.txt" -f $DiskNumber)
'--- generated ' + (Get-Date) + ' ---' | Out-File -LiteralPath $layout -Encoding UTF8
Get-Disk -Number $DiskNumber | Format-List Number, FriendlyName, PartitionStyle, Size, IsBoot, IsSystem, HealthStatus | Out-String | Out-File -LiteralPath $layout -Append -Encoding UTF8
Get-Partition -DiskNumber $DiskNumber | Sort-Object Offset |
    Format-Table PartitionNumber, DriveLetter, Offset, Size, IsActive, IsBoot, IsSystem, Type | Out-String | Out-File -LiteralPath $layout -Append -Encoding UTF8
Write-Host ('layout: ' + $layout)
Write-Host 'Also copy the .bin file to a USB stick or cloud drive, and make a full C: partition image separately.'
