#requires -Version 5.1
<#
.SYNOPSIS
    Post-upgrade maintenance loop for an in-place Windows 11 upgrade.
.DESCRIPTION
    1) extends the rollback ("Go back") window to 60 days
    2) runs slmgr /ato and reports license status
    3) lists devices with problems
    4) Windows Update: software updates (loops until none left or reboot required)
    5) Windows Update: driver updates (only when no reboot is pending)
    Run it again after each required reboot until it reports "DONE" / nothing left.
    MUST run as Administrator. Logs to <script dir>\post-upgrade-log.txt
#>
param(
    [int]$UninstallWindowDays = 60,
    [int]$MaxSoftwareRounds = 4,
    [int]$MaxDriverRounds = 2,
    [switch]$SkipActivation
)
$ErrorActionPreference = 'Continue'
$log = Join-Path $PSScriptRoot 'post-upgrade-log.txt'

function Log([string]$m) {
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m
    Add-Content -LiteralPath $log -Value $line -Encoding UTF8
    Write-Host $line
}
function FreeGB { [math]::Round((Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'").FreeSpace / 1GB, 2) }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host 'ERROR: run this script as Administrator.'; exit 1 }

$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Log '========== POST-UPGRADE MAINTENANCE =========='
Log ('OS: {0} / {1} / build {2}.{3} / EditionID={4}' -f $cv.ProductName, $cv.DisplayVersion, $cv.CurrentBuild, $cv.UBR, $cv.EditionID)
Log ('free C: = {0} GB ; Windows.old exists = {1}' -f (FreeGB), (Test-Path 'C:\Windows.old'))

# ---------- 1) rollback window ----------
Log '--- [1/5] Extend uninstall window ---'
& dism.exe /Online /Set-OSUninstallWindow "/Value:$UninstallWindowDays" | Out-Null
$uw = (Get-ItemProperty 'HKLM:\SYSTEM\Setup' -Name UninstallWindow -ErrorAction SilentlyContinue).UninstallWindow
Log ('UninstallWindow (HKLM\SYSTEM\Setup) = ' + $uw + '   (DISM errors 1638/10 while an update is pending are harmless if the value is already set)')

# ---------- 2) activation ----------
Log '--- [2/5] Activation ---'
if (-not $SkipActivation) {
    & cscript.exe //nologo C:\Windows\System32\slmgr.vbs /ato | Out-Null
    Start-Sleep -Seconds 3
}
$lic = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationId='55c92734-d682-4d71-983e-d6ec3f16059f'"
foreach ($p in $lic) {
    $st = switch ($p.LicenseStatus) { 1 { 'Licensed' } 2 { 'OOBGrace' } 3 { 'OutOfBoxGrace' } 5 { 'Notification (not activated)' } 6 { 'ExtendedGrace' } default { [string]$p.LicenseStatus } }
    Log ('license: {0} | {1} | status={2} ({3}) | grace={4} min | key={5}' -f $p.Name, $p.Description, $p.LicenseStatus, $st, $p.GracePeriodRemaining, $p.PartialProductKey)
}

# ---------- 3) device problems ----------
Log '--- [3/5] Devices with problems ---'
$bad = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'OK' -and $_.Status -ne 'Unknown' })
if ($bad.Count -eq 0) { Log 'no problem devices' } else { foreach ($d in $bad) { Log ('  [' + $d.Class + '] ' + $d.FriendlyName + ' - ' + $d.Status + ' | ' + $d.InstanceId) } }

# ---------- Windows Update via COM (works on Win10/Win11, does not need the Settings UI) ----------
function Run-WU([string]$kind, [string]$criteria, [int]$maxRounds) {
    try {
        $session = New-Object -ComObject Microsoft.Update.Session
        $session.ClientApplicationID = 'post-upgrade'
        $searcher = $session.CreateUpdateSearcher()
        $searcher.ServerSelection = 2   # Windows Update, not WSUS
        $searcher.Online = $true
        for ($round = 1; $round -le $maxRounds; $round++) {
            Log ('  searching ' + $kind + ' (round ' + $round + ') ... may take several minutes')
            try { $result = $searcher.Search($criteria) } catch { Log ('  SEARCH ERROR: ' + $_.Exception.Message); break }
            $n = $result.Updates.Count
            Log ('  found ' + $kind + ': ' + $n)
            if ($n -eq 0) { break }
            $toDownload = New-Object -ComObject Microsoft.Update.UpdateColl
            foreach ($u in $result.Updates) {
                try { if (-not $u.EulaAccepted) { $u.AcceptEula() } } catch {}
                if (-not $u.IsDownloaded) { $toDownload.Add($u) | Out-Null }
                Log ('    - ' + $u.Title)
            }
            if ($toDownload.Count -gt 0) {
                Log ('  downloading ' + $toDownload.Count + ' ...')
                $dl = $session.CreateUpdateDownloader(); $dl.Updates = $toDownload
                $dr = $dl.Download(); Log ('  download result code = ' + $dr.ResultCode + ' (2=succeeded)')
            }
            $toInstall = New-Object -ComObject Microsoft.Update.UpdateColl
            foreach ($u in $result.Updates) { if ($u.IsDownloaded) { $toInstall.Add($u) | Out-Null } }
            if ($toInstall.Count -eq 0) { Log '  nothing to install'; break }
            Log ('  installing ' + $toInstall.Count + ' ... this can take 10-40 minutes')
            $inst = $session.CreateUpdateInstaller(); $inst.Updates = $toInstall
            $ir = $inst.Install()
            Log ('  install result code = ' + $ir.ResultCode + '  RebootRequired=' + $ir.RebootRequired)
            if ($ir.RebootRequired) { return 'REBOOT_REQUIRED' }
        }
    } catch { Log ('  WU ERROR: ' + $_.Exception.Message) }
    return 'DONE'
}

# ---------- 4) software updates ----------
Log '--- [4/5] Windows Update: software ---'
$r = Run-WU 'updates' "IsInstalled=0 and Type='Software' and IsHidden=0" $MaxSoftwareRounds
Log ('software updates result: ' + $r)

# ---------- 5) driver updates ----------
if ($r -ne 'REBOOT_REQUIRED') {
    Log '--- [5/5] Windows Update: drivers ---'
    $r2 = Run-WU 'drivers' "IsInstalled=0 and Type='Driver' and IsHidden=0" $MaxDriverRounds
    Log ('driver updates result: ' + $r2)
} else {
    Log '--- [5/5] drivers skipped (reboot first, then run this script again) ---'
}

$cv2 = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Log ('OS build after: {0}.{1} ; free C: = {2} GB' -f $cv2.CurrentBuild, $cv2.UBR, (FreeGB))
Log 'NOTE: if RebootRequired, reboot and run this script again. Between heavy update rounds, run 02-reclaim-space.ps1 (or StartComponentCleanup + clear WU/DO cache) so disk space does not run out.'
Log '========== DONE =========='
