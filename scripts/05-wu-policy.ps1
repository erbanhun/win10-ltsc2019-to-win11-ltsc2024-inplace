#requires -Version 5.1
<#
.SYNOPSIS
    Windows Update "keep updating, but under control" policy (apply or -Revert).
.DESCRIPTION
    Apply:
      - AU\NoAutoUpdate = 0, AU\AUOptions = 3 (auto download, notify before install)
      - AU\NoAutoRebootWithLoggedOnUsers = 1
      - WindowsUpdate\ExcludeWUDriversInQualityUpdate = 1 (no driver updates from WU)
      - UX\Settings\IsContinuousInnovationOptedIn = 0
      - removes legacy "disable Windows Update UI" policy: SetDisableUXWUAccess
    -Revert:
      restores every value recorded in wu-policy-backup.json (original values are never overwritten
      by a later run of the script).
    MUST run as Administrator. Policy changes apply at the next update scan.
#>
param([switch]$Revert)
$ErrorActionPreference = 'Continue'
$bkFile = Join-Path $PSScriptRoot 'wu-policy-backup.json'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host 'ERROR: run this script as Administrator.'; exit 1 }

function Log([string]$m) { Write-Host ('[{0:HH:mm:ss}] {1}' -f (Get-Date), $m) }

if ($Revert) {
    if (-not (Test-Path -LiteralPath $bkFile)) { Write-Host ('ERROR: backup not found: ' + $bkFile); exit 1 }
    $bk = Get-Content -LiteralPath $bkFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Log 'RESTORE Windows Update policy'
    foreach ($it in @($bk.Reg | Where-Object { $_ })) {
        $p = [string]$it.Path; $n = [string]$it.Name
        try {
            if (-not (Test-Path -LiteralPath $p)) { New-Item -Path $p -Force | Out-Null }
            if (-not $it.Existed) {
                if ((Get-Item -LiteralPath $p).GetValueNames() -contains $n) { Remove-ItemProperty -LiteralPath $p -Name $n -Force -ErrorAction Stop }
                Log ('  removed ' + $p + ' :: ' + $n)
                continue
            }
            switch ([string]$it.Kind) {
                'DWord' { New-ItemProperty -LiteralPath $p -Name $n -Value ([int]$it.Value) -PropertyType DWord -Force -ErrorAction Stop | Out-Null }
                default { New-ItemProperty -LiteralPath $p -Name $n -Value ([string]$it.Value) -PropertyType String -Force -ErrorAction Stop | Out-Null }
            }
            Log ('  restored ' + $p + ' :: ' + $n + ' = ' + $it.Value + ' (' + $it.Kind + ')')
        } catch { Log ('  FAIL ' + $p + ' :: ' + $n + ' -> ' + $_.Exception.Message) }
    }
    Log 'Done. Run "Check for updates" once to refresh the client.'
    exit 0
}

$items = New-Object System.Collections.ArrayList
$seen = @{}
if (Test-Path -LiteralPath $bkFile) {
    try {
        $old = Get-Content -LiteralPath $bkFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($o in @($old.Reg | Where-Object { $_ })) { [void]$items.Add($o); $seen[([string]$o.Path + '|' + [string]$o.Name)] = $true }
        Log ('existing backup loaded: ' + $items.Count + ' entries (originals preserved)')
    } catch { Log ('WARN: cannot parse existing backup, starting fresh: ' + $_.Exception.Message) }
}

function Set-RegVal {
    param([string]$Path, [string]$Name, [int]$Value, [string]$Desc)
    try {
        if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
        $existed = $false; $oldKind = 'None'; $oldStr = $null
        if ($key.GetValueNames() -contains $Name) {
            $existed = $true; $oldKind = $key.GetValueKind($Name).ToString()
            $oldStr = [string]$key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        }
        $k = $Path + '|' + $Name
        if (-not $seen.ContainsKey($k)) {
            [void]$items.Add([pscustomobject]@{ Path = $Path; Name = $Name; Existed = $existed; Kind = $oldKind; Value = $oldStr })
            $seen[$k] = $true
        }
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType DWord -Force -ErrorAction Stop | Out-Null
        Log ('  [ok] {0}: {1} = {2} (was {3} {4})' -f $Desc, $Name, $Value, $oldKind, $oldStr)
    } catch { Log ('  [FAIL] {0}: {1} -> {2}' -f $Desc, $Name, $_.Exception.Message) }
}

$wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$au = "$wu\AU"
Log 'APPLY Windows Update policy'
Set-RegVal -Path $au -Name 'NoAutoUpdate' -Value 0 -Desc 'automatic updates enabled'
Set-RegVal -Path $au -Name 'AUOptions' -Value 3 -Desc 'AU option 3 = auto download, notify before install'
Set-RegVal -Path $au -Name 'NoAutoRebootWithLoggedOnUsers' -Value 1 -Desc 'no auto restart while signed in'
Set-RegVal -Path $wu -Name 'ExcludeWUDriversInQualityUpdate' -Value 1 -Desc 'exclude drivers from WU'
Set-RegVal -Path 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' -Name 'IsContinuousInnovationOptedIn' -Value 0 -Desc 'no continuous innovation / latest-as-soon toggle'

# remove legacy policy that hides the Settings > Windows Update page entirely
try {
    if (Test-Path -LiteralPath $wu) {
        $key = Get-Item -LiteralPath $wu -ErrorAction Stop
        if ($key.GetValueNames() -contains 'SetDisableUXWUAccess') {
            $ov = [string]$key.GetValue('SetDisableUXWUAccess', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $k = $wu + '|SetDisableUXWUAccess'
            if (-not $seen.ContainsKey($k)) {
                [void]$items.Add([pscustomobject]@{ Path = $wu; Name = 'SetDisableUXWUAccess'; Existed = $true; Kind = $key.GetValueKind('SetDisableUXWUAccess').ToString(); Value = $ov })
                $seen[$k] = $true
            }
            Remove-ItemProperty -LiteralPath $wu -Name 'SetDisableUXWUAccess' -Force -ErrorAction Stop
            Log ('  [ok] removed legacy SetDisableUXWUAccess (was ' + $ov + ')')
        } else { Log '  [skip] SetDisableUXWUAccess already absent' }
    }
} catch { Log ('  [FAIL] remove SetDisableUXWUAccess -> ' + $_.Exception.Message) }

[pscustomobject]@{ SavedAt = (Get-Date).ToString('s'); Reg = $items } | ConvertTo-Json -Depth 6 |
    Set-Content -LiteralPath $bkFile -Encoding UTF8
Log ('backup saved: ' + $bkFile + ' (' + $items.Count + ' entries)')

Log '--- verify ---'
Log ('NoAutoUpdate = ' + (Get-ItemProperty -LiteralPath $au -Name NoAutoUpdate -ErrorAction SilentlyContinue).NoAutoUpdate)
Log ('AUOptions = ' + (Get-ItemProperty -LiteralPath $au -Name AUOptions -ErrorAction SilentlyContinue).AUOptions)
Log ('ExcludeWUDriversInQualityUpdate = ' + (Get-ItemProperty -LiteralPath $wu -Name ExcludeWUDriversInQualityUpdate -ErrorAction SilentlyContinue).ExcludeWUDriversInQualityUpdate)
Log ('SetDisableUXWUAccess present = ' + ((Get-Item -LiteralPath $wu).GetValueNames() -contains 'SetDisableUXWUAccess'))
Log 'NOTE: "Some settings are managed by your organization" on the WU page is the expected sign of this policy.'
Log 'NOTE: to undo:  .\05-wu-policy.ps1 -Revert'
