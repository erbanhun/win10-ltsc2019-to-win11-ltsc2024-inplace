# 08 · 精简与 Windows Update 策略（可选）

⚠️ 全部为可选操作。LTSC 本身比消费者版干净得多，**不要**为了“优化”去删系统组件或禁用安全相关服务。下面都是低风险项，且每项都可还原。

## 8.1 Windows 11 低风险关闭项

| 类别 | 具体项 | 注册表位置 / 值 |
|---|---|---|
| 遥测与诊断 | 诊断数据关闭（企业版允许 `0`） | `HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection` → `AllowTelemetry = 0` (DWORD) |
| | 量身定制体验 | `HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Privacy` → `TailoredExperiencesWithDiagnosticDataEnabled = 0` |
| | 反馈频率 | `HKCU\SOFTWARE\Microsoft\Siuf\Rules` → `NumberOfSIUFInPeriod = 0` |
| | 广告 ID | `HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\AdvertisingInfo` → `Enabled = 0` |
| | 应用启动跟踪 | `…\Explorer\Advanced` → `Start_TrackProgs = 0` |
| | 墨迹/键入个性化 | `HKCU\SOFTWARE\Microsoft\Personalization\Settings` → `AcceptedPrivacyPolicy = 0`；`InputPersonalization` → `RestrictImplicitInkCollection=1`、`RestrictImplicitTextCollection=1`；`InputPersonalization\TrainedDataStore` → `HarvestContacts=0` |
| | 服务 | `DiagTrack`、`dmwappushservice` → Disabled + 停止 |
| | 计划任务（`\Microsoft\Windows\Application Experience\`、`\Customer Experience Improvement Program\`） | 禁用：`Microsoft Compatibility Appraiser Exp`、`PcaPatchDbTask`、`MareBackup`、`Consolidator`、`UsbCeip`（24H2 任务名，旧版可能是 `Microsoft Compatibility Appraiser` / `ProgramDataUpdater`） |
| 搜索联网 | 禁用 Web/Bing/云搜索、搜索要点、Cortana | `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search` → `AllowCortana=0`、`DisableWebSearch=1`、`ConnectedSearchUseWeb=0`、`AllowCloudSearch=0`、`AllowSearchToUseLocation=0`、`EnableDynamicContentInWSB=0`；`HKCU\…\CurrentVersion\Search` → `BingSearchEnabled=0`、`CortanaConsent=0`；`HKCU\…\Explorer\Advanced` → `DisableSearchBoxSuggestions=1` |
| 开始菜单推荐 | 推荐/账户通知/个性化站点 | `HKCU\…\Explorer\Advanced` → `Start_IrisRecommendations=0`、`Start_AccountNotifications=0`；`HKLM\SOFTWARE\Policies\Microsoft\Windows\Explorer` → `HideRecommendedPersonalizedSites=1` |
| 系统建议/推广 | 云内容、消费级特性、Scoobe、锁屏花絮 | `HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent` → `DisableCloudOptimizedContent=1`、`DisableConsumerAccountStateContent=1`、`DisableWindowsConsumerFeatures=1`、`DisableSoftLanding=1`、`DisableWindowsSpotlightFeatures=1`；`HKCU\…\UserProfileEngagement` → `ScoobeSystemSettingEnabled=0`；`HKCU\…\ContentDeliveryManager` → `ContentDeliveryAllowed=0`、`SubscribedContentEnabled=0`、`SystemPaneSuggestionsEnabled=0`、`SilentInstalledAppsEnabled=0`、`OemPreInstalledAppsEnabled=0`、`PreInstalledAppsEnabled=0`、`SoftLandingEnabled=0`、`RotatingLockScreenEnabled=0`、`RotatingLockScreenOverlayEnabled=0`，及 `SubscribedContent-310093/338387/338388/338389/338393/338394/353694/353696Enabled = 0` |
| 位置服务 | 策略+同意存储+服务 | `HKLM\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors` → `DisableLocation=1`；`HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location` → `Value="Deny"`；`lfsvc` 改为 Manual + 停止 |
| 传递优化 | 不走 P2P 上传 | `HKLM\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization` → `DODownloadMode = 0`（仅 HTTP） |
| Edge | 启动增强、后台驻留、推荐 | `HKLM\SOFTWARE\Policies\Microsoft\Edge` → `StartupBoostEnabled=0`、`BackgroundModeEnabled=0`、`ShowRecommendationsEnabled=0` |
| 视觉效果 | 最佳性能（保留 ClearType 字体平滑） | `HKCU\Control Panel\Desktop` → `UserPreferencesMask`（Binary）= `90 12 03 80 10 00 00 00`；`HKCU\…\WindowMetrics` → `MinAnimate="0"`；`…\Explorer\Advanced` → `TaskbarAnimations=0`；`…\Themes\Personalize` → `EnableTransparency=0`；`…\Explorer\VisualEffects` → `VisualFXSetting=2` |
| 可选服务 | SysMain、PcaSvc | 改为 Disabled（SSD 上收益小；PcaSvc 为兼容性助手，关闭不影响运行） |

**HKCU 类改动**（开始菜单、视觉效果、任务栏）需要**注销重登或重启**才体现。

### 有取舍、建议保留的项

| 项 | 为什么不关 |
|---|---|
| **WSearch**（Windows Search 索引） | 关掉后开始菜单/设置搜索的文件结果会失效或退化（只有 Everything 顶不了开始菜单搜索）；实测 SearchIndexer 仅约 38 MB 内存。我们已把 Web 搜索单独关了，收益已经拿到 |
| **Spooler**（打印后台） | 即使没实体打印机，`Microsoft Print to PDF`/XPS/Fax 虚拟打印机都依赖它；关掉后“导出为 PDF”会失败。只省几 MB，不值 |
| 遥测/兼容性任务之外的系统服务 | 不要碰：`OneSyncSvc`、`UnistoreSvc`、`UserDataSvc`、`CDPUserSvc`（开始/搜索/账户）、`WpnService`（通知）、`mpssvc/BFE`（防火墙）、`wscsvc`（安全中心）、`Audio*`、`Dhcp`、`Dnscache` 等 |

### 第三方自启动（往往比系统项更占资源）

查询：`HKCU\Software\Microsoft\Windows\CurrentVersion\Run`、`HKLM\...\Run`、启动文件夹、任务计划。
禁用：设置 → 应用 → 启动，或任务管理器 → 启动应用；也可以写注册表 `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run` 对应值首字节改 `03`（`03 00 00 00 00 00 00 00 00 00 00 00` = 禁用；`02 …` = 启用）。例如把网盘客户端、某个 AI 助手的常驻自启项设为禁用，重启后在任务管理器里确认对应进程不再出现。

## 8.2 Windows Update：可控化，而不是关闭

**结论：不要关闭自动更新**（企业版 LTSC 没有功能更新打扰；装有第三方杀软时 Defender 实时保护处于关闭状态，安全补丁不能少）。相比完全禁用，推荐只做“可控化”：

```powershell
$wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$au = "$wu\AU"
New-Item $au -Force | Out-Null
New-ItemProperty $au -Name NoAutoUpdate -Value 0 -PropertyType DWord -Force                    # 允许更新
New-ItemProperty $au -Name AUOptions -Value 3 -PropertyType DWord -Force                        # 自动下载、通知后再安装
New-ItemProperty $au -Name NoAutoRebootWithLoggedOnUsers -Value 1 -PropertyType DWord -Force   # 有人登录时不自动重启
New-ItemProperty $wu -Name ExcludeWUDriversInQualityUpdate -Value 1 -PropertyType DWord -Force # 不让 WU 装驱动
New-ItemProperty 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' -Name IsContinuousInnovationOptedIn -Value 0 -PropertyType DWord -Force
```

- `AUOptions=3` 与 WUfB 的“延迟 30 天”（`DeferQualityUpdates`）互斥，二选一；要延迟部署的话换成后者并不要设 `AUOptions`。
- 生效时机：下次扫描（设置 → Windows 更新 → 检查更新）。
- **踩坑**：检查旧策略是否残留。本例发现 `NoAutoUpdate` 原为 `1`，且 `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate` 下还有 `SetDisableUXWUAccess = 1`（“删除使用所有 Windows 更新功能的访问权限”）——它会让设置里的更新页面整个打不开。修法：删除 `SetDisableUXWUAccess`，再把其它值按上表设好。
- 设置页顶部出现“某些设置由你的组织来管理”是策略生效的正常提示，不是故障。

## 8.3 备份与还原原则（给脚本作者的提醒）

1. 每改一个注册表值/服务/任务，**先读旧值并落盘**（例如一个 `*.json` 备份文件）。
2. **防覆盖**：若已存在备份文件，不要用“改后值”覆盖第一次记录的“原始值”——否则覆盖后再改回来是假的。表现是日志里所有 `(was: ...)` 都等于新值。
3. 服务还原需要记录的是 `StartType` 原值；计划任务需记录原 State；HKCU 二进制值用 base64 存。
4. 提供“恢复默认”脚本；HKCU 类改完要提示“注销或重启后生效”。
5. 不做不可逆改动；不直接删系统目录。

对应脚本：`scripts/06-win11-tweaks.ps1`（8.1 的全部项，`-Revert` 还原）、`scripts/05-wu-policy.ps1`（8.2 的策略与旧策略清理，`-Revert` 还原）。两份脚本的备份逻辑都做了“已存在备份不覆盖首次记录的原值”，并在脚本目录生成 `tweaks-backup.json` / `wu-policy-backup.json`。
