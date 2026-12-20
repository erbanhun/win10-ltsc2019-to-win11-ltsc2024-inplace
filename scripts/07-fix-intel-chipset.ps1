#requires -Version 5.1
<#
.SYNOPSIS
    Install an Intel chipset INF (Alder Lake PCH-S etc.) to fix "PCI device" / "SM Bus Controller" Code 28.
.DESCRIPTION
    Typical use: after upgrading to Windows 11 24H2, Device Manager still shows
      - PCI\VEN_8086&DEV_7AA4  -> Intel(R) SPI (flash) Controller - 7AA4
      - PCI\VEN_8086&DEV_7AA3  -> Intel(R) SMBus - 7AA3
    Get the small INF package from Microsoft Update Catalog (search by hardware ID,
    e.g. "INTEL - System - 10.1.37.7"), extract the .cab, then point this script to
    AlderLakePCH-SSystem.inf. Exit code 3010 means installed, reboot to finish binding.
    MUST run as Administrator. Takes effect after a reboot.
.EXAMPLE
    .\07-fix-intel-chipset.ps1 -InfPath 'D:\Download\intel-chipset-10.1.37.7\AlderLakePCH-SSystem.inf'
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$InfPath
)
$ErrorActionPreference = 'Continue'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host 'ERROR: run this script as Administrator.'; exit 1 }
if (-not (Test-Path -LiteralPath $InfPath)) { Write-Host ('ERROR: INF not found: ' + $InfPath); exit 1 }

Write-Host ('INF: ' + $InfPath)
$before = @(Get-PnpDevice -PresentOnly | Where-Object { $_.Status -ne 'OK' -and $_.Status -ne 'Unknown' })
Write-Host ('problem devices BEFORE: ' + $(if ($before.Count) { ($before | ForEach-Object { $_.FriendlyName + ' [' + $_.Status + ']' }) -join '; ' } else { 'none' }))

Write-Host '--- pnputil /add-driver /install ---'
& pnputil.exe /add-driver "$InfPath" /install
Write-Host ('pnputil exit code = ' + $LASTEXITCODE + '   (0 = done, 3010 = installed, reboot required, 259 = nothing to do)')

Write-Host '--- pnputil /scan-devices ---'
& pnputil.exe /scan-devices | Out-Null
Start-Sleep -Seconds 5

$after = @(Get-PnpDevice -PresentOnly | Where-Object { $_.Status -ne 'OK' -and $_.Status -ne 'Unknown' })
Write-Host ('problem devices AFTER : ' + $(if ($after.Count) { ($after | ForEach-Object { $_.FriendlyName + ' [' + $_.Status + '] ' + $_.InstanceId }) -join '; ' } else { 'none' }))
foreach ($dev in 'PCI\VEN_8086&DEV_7AA3', 'PCI\VEN_8086&DEV_7AA4') {
    $d = Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like ($dev + '*') } | Select-Object -First 1
    if ($d) { Write-Host ('  ' + $dev + ' -> ' + $d.FriendlyName + ' [' + $d.Status + ']') }
}
Write-Host 'If pnputil returned 3010, reboot now; the devices should then show the Intel names above.'
