#requires -Version 5.1
<#
.SYNOPSIS
    Reclaim space on C: before/after a feature upgrade or a big cumulative update.
.DESCRIPTION
    - DISM /StartComponentCleanup (servicing-component cleanup; safe, keeps uninstall ability)
    - clears Windows Update download cache (stops wuauserv first)
    - clears Delivery Optimization cache (stops DoSvc first)
    - clears Windows' Temp and the user's Temp
    - reports free space against the C: drive
    MUST run as Administrator. Does NOT touch Windows.old or user data.
#>
param(
    [switch]$SkipDism
)
$ErrorActionPreference = 'Continue'

function Log([string]$m) { Write-Host ('[{0:HH:mm:ss}] {1}' -f (Get-Date), $m) }
function FreeGB { [math]::Round((Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'").FreeSpace / 1GB, 2) }
function DirGB([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { return 0 }
    [math]::Round(((Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum / 1GB), 2)
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host 'ERROR: run this script as Administrator.'; exit 1 }

Log ('free C: before = ' + (FreeGB) + ' GB ; WinSxS = ' + (DirGB 'C:\Windows\WinSxS') + ' GB')

if (-not $SkipDism) {
    Log 'DISM /StartComponentCleanup ... (can take minutes to an hour; do not close the window)'
    $t0 = Get-Date
    & dism.exe /Online /Cleanup-Image /StartComponentCleanup
    Log ('DISM exit = ' + $LASTEXITCODE + ' ; elapsed = ' + [math]::Round(((Get-Date) - $t0).TotalMinutes, 1) + ' min ; free = ' + (FreeGB) + ' GB ; WinSxS = ' + (DirGB 'C:\Windows\WinSxS') + ' GB')
}

Log 'clear WU download cache'
Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
$sd = 'C:\Windows\SoftwareDistribution\Download'
$b = DirGB $sd
Get-ChildItem -LiteralPath $sd -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Log ('  SoftwareDistribution\Download: ' + $b + ' -> ' + (DirGB $sd) + ' GB')
Start-Service wuauserv -ErrorAction SilentlyContinue

Log 'clear Delivery Optimization cache'
Stop-Service DoSvc -Force -ErrorAction SilentlyContinue
$do = 'C:\Windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache'
$b = DirGB $do
Get-ChildItem -LiteralPath $do -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Log ('  DO cache: ' + $b + ' -> ' + (DirGB $do) + ' GB')
Start-Service DoSvc -ErrorAction SilentlyContinue

Log 'clear temp folders'
foreach ($t in 'C:\Windows\Temp', $env:TEMP) {
    $b = DirGB $t
    Get-ChildItem -LiteralPath $t -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    Log ('  ' + $t + ': ' + $b + ' -> ' + (DirGB $t) + ' GB (files in use are skipped)')
}

Log ('free C: after = ' + (FreeGB) + ' GB')
