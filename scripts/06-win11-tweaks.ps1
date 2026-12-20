#requires -Version 5.1
<#
.SYNOPSIS
    Windows 11 low-risk privacy / recommendation / visual tweaks (apply or -Revert).
.DESCRIPTION
    Apply (default):
      telemetry & diagnostics off, web/Bing/cloud search off, Start recommendations off,
      suggestions & consumer/cloud content off, location off, Delivery Optimization no P2P,
      Edge startup boost / background mode off, best-performance visuals (keeps ClearType),
      optional services SysMain & PcaSvc off.
      Services intentionally NOT touched: WSearch (Start/Settings search), Spooler (Print to PDF etc.).
    -Revert:
      restores every registry value / service start type / task state recorded in
      tweaks-backup.json. (Original values are never overwritten by a later apply run.)
    MUST run as Administrator. HKCU changes need sign-out / sign-in (or reboot) to fully apply.
    Tested on: Windows 11 Enterprise LTSC 2024 (26100). Task names may differ on other builds.
#>
param([switch]$Revert)
$ErrorActionPreference = 'Continue'
$bkFile = Join-Path $PSScriptRoot 'tweaks-backup.json'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host 'ERROR: run this script as Administrator.'; exit 1 }
function Log([string]$m) { Write-Host ('[{0:HH:mm:ss}] {1}' -f (Get-Date), $m) }

if ($Revert) {
    if (-not (Test-Path -LiteralPath $bkFile)) { Write-Host ('ERROR: backup not found: ' + $bkFile); exit 1 }
    $bk = Get-Content -LiteralPath $bkFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Log 'RESTORE tweaks from backup'
    foreach ($it in @($bk.Reg | Where-Object { $_ })) {
        $p = [string]$it.Path; $n = [string]$it.Name
        try {
            if (-not (Test-Path -LiteralPath $p)) { New-Item -Path $p -Force | Out-Null }
            if (-not $it.Existed) {
                if ((Get-Item -LiteralPath $p).GetValueNames() -contains $n) { Remove-ItemProperty -LiteralPath $p -Name $n -Force -ErrorAction Stop }
                Log ('  removed ' + $n)
                continue
            }
            switch ([string]$it.Kind) {
                'DWord'  { New-ItemProperty -LiteralPath $p -Name $n -Value ([int]$it.Value) -PropertyType DWord -Force -ErrorAction Stop | Out-Null }
                'QWord'  { New-ItemProperty -LiteralPath $p -Name $n -Value ([long]$it.Value) -PropertyType QWord -Force -ErrorAction Stop | Out-Null }
                'Binary' { New-ItemProperty -LiteralPath $p -Name $n -Value ([Convert]::FromBase64String([string]$it.Value)) -PropertyType Binary -Force -ErrorAction Stop | Out-Null }
                default  { New-ItemProperty -LiteralPath $p -Name $n -Value ([string]$it.Value) -PropertyType String -Force -ErrorAction Stop | Out-Null }
            }
            Log ('  restored ' + $p + ' :: ' + $n + ' = ' + $it.Value + ' (' + $it.Kind + ')')
        } catch { Log ('  FAIL ' + $p + ' :: ' + $n + ' -> ' + $_.Exception.Message) }
    }
    foreach ($s in @($bk.Svc | Where-Object { $_ })) {
        try {
            Set-Service -Name ([string]$s.Name) -StartupType ([string]$s.OldStart) -ErrorAction Stop
            if ($s.OldStart -match 'Automatic') { Start-Service -Name ([string]$s.Name) -ErrorAction SilentlyContinue }
            Log ('  service ' + $s.Name + ' -> ' + $s.OldStart)
        } catch { Log ('  FAIL service ' + $s.Name + ' -> ' + $_.Exception.Message) }
    }
    foreach ($t in @($bk.Task | Where-Object { $_ })) {
        try { Enable-ScheduledTask -TaskPath ([string]$t.TaskPath) -TaskName ([string]$t.TaskName) -ErrorAction Stop | Out-Null; Log ('  task enabled: ' + $t.TaskName) }
        catch { Log ('  FAIL task ' + $t.TaskName + ' -> ' + $_.Exception.Message) }
    }
    Log 'Done. Sign out / in (or reboot) for HKCU changes.'
    exit 0
}

# ------------------------------------------------------------------ data ----
$hk = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion'
$lm = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows'
$regSpecs = @(
    # telemetry / diagnostics
    @{P="$lm\DataCollection"; N='AllowTelemetry'; K='DWord'; V=0; D='telemetry off (Enterprise)'},
    @{P="$hk\Privacy"; N='TailoredExperiencesWithDiagnosticDataEnabled'; K='DWord'; V=0; D='tailored experiences off'},
    @{P='HKCU:\SOFTWARE\Microsoft\Siuf\Rules'; N='NumberOfSIUFInPeriod'; K='DWord'; V=0; D='feedback prompts off'},
    @{P="$hk\AdvertisingInfo"; N='Enabled'; K='DWord'; V=0; D='advertising ID off'},
    @{P="$hk\Explorer\Advanced"; N='Start_TrackProgs'; K='DWord'; V=0; D='app launch tracking off'},
    @{P='HKCU:\SOFTWARE\Microsoft\Personalization\Settings'; N='AcceptedPrivacyPolicy'; K='DWord'; V=0; D='inking/typing personalization off'},
    @{P='HKCU:\SOFTWARE\Microsoft\InputPersonalization'; N='RestrictImplicitInkCollection'; K='DWord'; V=1; D='ink collection restricted'},
    @{P='HKCU:\SOFTWARE\Microsoft\InputPersonalization'; N='RestrictImplicitTextCollection'; K='DWord'; V=1; D='text collection restricted'},
    @{P='HKCU:\SOFTWARE\Microsoft\InputPersonalization\TrainedDataStore'; N='HarvestContacts'; K='DWord'; V=0; D='contact harvest off'},
    # web / cloud search
    @{P="$lm\Windows Search"; N='AllowCortana'; K='DWord'; V=0; D='Cortana off'},
    @{P="$lm\Windows Search"; N='DisableWebSearch'; K='DWord'; V=1; D='web search off'},
    @{P="$lm\Windows Search"; N='ConnectedSearchUseWeb'; K='DWord'; V=0; D='connected search web off'},
    @{P="$lm\Windows Search"; N='AllowCloudSearch'; K='DWord'; V=0; D='cloud content search off'},
    @{P="$lm\Windows Search"; N='AllowSearchToUseLocation'; K='DWord'; V=0; D='search location off'},
    @{P="$lm\Windows Search"; N='EnableDynamicContentInWSB'; K='DWord'; V=0; D='search highlights off'},
    @{P="$hk\Search"; N='BingSearchEnabled'; K='DWord'; V=0; D='Bing search off'},
    @{P="$hk\Search"; N='CortanaConsent'; K='DWord'; V=0; D='Cortana consent off'},
    @{P="$hk\Explorer\Advanced"; N='DisableSearchBoxSuggestions'; K='DWord'; V=1; D='search box suggestions off'},
    # Start menu
    @{P="$hk\Explorer\Advanced"; N='Start_IrisRecommendations'; K='DWord'; V=0; D='Start recommendations off'},
    @{P="$hk\Explorer\Advanced"; N='Start_AccountNotifications'; K='DWord'; V=0; D='Start account notifications off'},
    @{P="$lm\Explorer"; N='HideRecommendedPersonalizedSites'; K='DWord'; V=1; D='personalized sites off'},
    # consumer / cloud content
    @{P="$lm\CloudContent"; N='DisableCloudOptimizedContent'; K='DWord'; V=1; D='cloud content off'},
    @{P="$lm\CloudContent"; N='DisableConsumerAccountStateContent'; K='DWord'; V=1; D='consumer account content off'},
    @{P="$lm\CloudContent"; N='DisableWindowsConsumerFeatures'; K='DWord'; V=1; D='consumer features off'},
    @{P="$lm\CloudContent"; N='DisableSoftLanding'; K='DWord'; V=1; D='soft landing off'},
    @{P="$lm\CloudContent"; N='DisableWindowsSpotlightFeatures'; K='DWord'; V=1; D='Spotlight features off'},
    @{P="$hk\UserProfileEngagement"; N='ScoobeSystemSettingEnabled'; K='DWord'; V=0; D='setup suggestions off'},
    @{P="$hk\ContentDeliveryManager"; N='ContentDeliveryAllowed'; K='DWord'; V=0; D='content delivery off'},
    @{P="$hk\ContentDeliveryManager"; N='SubscribedContentEnabled'; K='DWord'; V=0; D='subscribed content off'},
    @{P="$hk\ContentDeliveryManager"; N='SystemPaneSuggestionsEnabled'; K='DWord'; V=0; D='settings pane suggestions off'},
    @{P="$hk\ContentDeliveryManager"; N='SilentInstalledAppsEnabled'; K='DWord'; V=0; D='silent suggested apps off'},
    @{P="$hk\ContentDeliveryManager"; N='OemPreInstalledAppsEnabled'; K='DWord'; V=0; D='OEM preinstalled apps off'},
    @{P="$hk\ContentDeliveryManager"; N='PreInstalledAppsEnabled'; K='DWord'; V=0; D='preinstalled apps off'},
    @{P="$hk\ContentDeliveryManager"; N='SoftLandingEnabled'; K='DWord'; V=0; D='soft landing off'},
    @{P="$hk\ContentDeliveryManager"; N='RotatingLockScreenEnabled'; K='DWord'; V=0; D='lock screen spotlight off'},
    @{P="$hk\ContentDeliveryManager"; N='RotatingLockScreenOverlayEnabled'; K='DWord'; V=0; D='lock screen fun facts off'},
    # location
    @{P="$lm\LocationAndSensors"; N='DisableLocation'; K='DWord'; V=1; D='location off (policy)'},
    @{P='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location'; N='Value'; K='String'; V='Deny'; D='location denied'},
    # Delivery Optimization (no peer-to-peer)
    @{P="$lm\DeliveryOptimization"; N='DODownloadMode'; K='DWord'; V=0; D='DO HTTP only, no peering'},
    # Edge
    @{P='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; N='StartupBoostEnabled'; K='DWord'; V=0; D='Edge startup boost off'},
    @{P='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; N='BackgroundModeEnabled'; K='DWord'; V=0; D='Edge background mode off'},
    @{P='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; N='ShowRecommendationsEnabled'; K='DWord'; V=0; D='Edge recommendations off'},
    # visual effects: best performance, keep ClearType font smoothing
    @{P='HKCU:\Control Panel\Desktop\WindowMetrics'; N='MinAnimate'; K='String'; V='0'; D='window animation off'},
    @{P="$hk\Explorer\Advanced"; N='TaskbarAnimations'; K='DWord'; V=0; D='taskbar animations off'},
    @{P="$hk\Themes\Personalize"; N='EnableTransparency'; K='DWord'; V=0; D='transparency off'},
    @{P="$hk\Explorer\VisualEffects"; N='VisualFXSetting'; K='DWord'; V=2; D='custom visual effects'},
    @{P='HKCU:\Control Panel\Desktop'; N='UserPreferencesMask'; K='Binary'; V=@(0x90, 0x12, 0x03, 0x80, 0x10, 0x00, 0x00, 0x00); D='UPM best performance'}
)
foreach ($s in 'SubscribedContent-310093Enabled', 'SubscribedContent-338387Enabled', 'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-338393Enabled', 'SubscribedContent-338394Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled') {
    $regSpecs += @{P="$hk\ContentDeliveryManager"; N=$s; K='DWord'; V=0; D='subscribed tips/lock screen'}
}
$svcSpecs = @(
    @{N='DiagTrack'; M='Disabled'},
    @{N='dmwappushservice'; M='Disabled'},
    @{N='lfsvc'; M='Manual'},
    @{N='SysMain'; M='Disabled'},
    @{N='PcaSvc'; M='Disabled'}
)
$taskSpecs = @(
    @{P='\Microsoft\Windows\Application Experience\'; N='Microsoft Compatibility Appraiser Exp'},
    @{P='\Microsoft\Windows\Application Experience\'; N='PcaPatchDbTask'},
    @{P='\Microsoft\Windows\Application Experience\'; N='MareBackup'},
    @{P='\Microsoft\Windows\Customer Experience Improvement Program\'; N='Consolidator'},
    @{P='\Microsoft\Windows\Customer Experience Improvement Program\'; N='UsbCeip'}
)

# ------------------------------------------------------------------ apply ---
$items = New-Object System.Collections.ArrayList
$svcs = New-Object System.Collections.ArrayList
$tasks = New-Object System.Collections.ArrayList
$seen = @{}
if (Test-Path -LiteralPath $bkFile) {
    try {
        $old = Get-Content -LiteralPath $bkFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($o in @($old.Reg | Where-Object { $_ })) { [void]$items.Add($o); $seen[([string]$o.Path + '|' + [string]$o.Name)] = $true }
        foreach ($o in @($old.Svc | Where-Object { $_ })) { [void]$svcs.Add($o) }
        foreach ($o in @($old.Task | Where-Object { $_ })) { [void]$tasks.Add($o) }
        Log ('existing backup loaded: reg=' + $items.Count + ' svc=' + $svcs.Count + ' task=' + $tasks.Count)
    } catch { Log ('WARN: cannot parse existing backup, starting fresh: ' + $_.Exception.Message) }
}

Log 'APPLY Windows 11 low-risk tweaks'
foreach ($r in $regSpecs) {
    $p = [string]$r.P; $n = [string]$r.N; $k = [string]$r.K
    try {
        if (-not (Test-Path -LiteralPath $p)) { New-Item -Path $p -Force -ErrorAction Stop | Out-Null }
        $key = Get-Item -LiteralPath $p -ErrorAction Stop
        $existed = $false; $oldKind = 'None'; $oldStr = $null
        if ($key.GetValueNames() -contains $n) {
            $existed = $true; $oldKind = $key.GetValueKind($n).ToString()
            $ov = $key.GetValue($n, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            if ($oldKind -eq 'Binary') { $oldStr = [Convert]::ToBase64String([byte[]]$ov) } else { $oldStr = [string]$ov }
        }
        $bkKey = $p + '|' + $n
        if (-not $seen.ContainsKey($bkKey)) {
            [void]$items.Add([pscustomobject]@{ Path = $p; Name = $n; Existed = $existed; Kind = $oldKind; Value = $oldStr })
            $seen[$bkKey] = $true
        }
        switch ($k) {
            'DWord'  { New-ItemProperty -LiteralPath $p -Name $n -Value ([int]$r.V) -PropertyType DWord -Force -ErrorAction Stop | Out-Null }
            'String' { New-ItemProperty -LiteralPath $p -Name $n -Value ([string]$r.V) -PropertyType String -Force -ErrorAction Stop | Out-Null }
            'Binary' { New-ItemProperty -LiteralPath $p -Name $n -Value ([byte[]]$r.V) -PropertyType Binary -Force -ErrorAction Stop | Out-Null }
        }
    } catch { Log ('  FAIL ' + $p + ' :: ' + $n + ' -> ' + $_.Exception.Message) }
}
Log ('  registry values processed: ' + $regSpecs.Count)

foreach ($s in $svcSpecs) {
    try {
        $o = Get-Service -Name $s.N -ErrorAction Stop
        if (-not ($svcs | Where-Object { $_.Name -eq $s.N })) { [void]$svcs.Add([pscustomobject]@{ Name = $s.N; OldStart = $o.StartType.ToString() }) }
        if ($o.Status -ne 'Stopped') { Stop-Service -Name $s.N -Force -ErrorAction SilentlyContinue }
        Set-Service -Name $s.N -StartupType $s.M -ErrorAction Stop
        Log ('  [ok] service ' + $s.N + ' -> ' + $s.M + ' (was ' + $o.StartType + ')')
    } catch { Log ('  [FAIL] service ' + $s.N + ' -> ' + $_.Exception.Message) }
}

foreach ($t in $taskSpecs) {
    try {
        $o = Get-ScheduledTask -TaskPath $t.P -TaskName $t.N -ErrorAction Stop
        if (-not ($tasks | Where-Object { $_.TaskPath -eq $t.P -and $_.TaskName -eq $t.N })) { [void]$tasks.Add([pscustomobject]@{ TaskPath = $t.P; TaskName = $t.N; OldState = $o.State.ToString() }) }
        if ($o.State -ne 'Disabled') { Disable-ScheduledTask -TaskPath $t.P -TaskName $t.N -ErrorAction Stop | Out-Null }
        Log ('  [ok] task ' + $t.N + ' -> Disabled (was ' + $o.State + ')')
    } catch { Log ('  [skip/FAIL] task ' + $t.N + ' -> ' + $_.Exception.Message) }
}

[pscustomobject]@{ SavedAt = (Get-Date).ToString('s'); Reg = $items; Svc = $svcs; Task = $tasks } | ConvertTo-Json -Depth 6 |
    Set-Content -LiteralPath $bkFile -Encoding UTF8
Log ('backup saved: ' + $bkFile)
Log 'NOTE: sign out and back in (or reboot) for Start menu / visual / search-box changes.'
Log 'NOTE: WSearch and Spooler were intentionally left enabled (see docs/08).'
Log 'NOTE: to undo:  .\06-win11-tweaks.ps1 -Revert'
