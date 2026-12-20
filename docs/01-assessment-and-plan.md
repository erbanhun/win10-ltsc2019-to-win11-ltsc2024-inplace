# 01 · 评估与路线选择

升级前先确认“能不能升、升到哪个版本、用什么方式升”。本页所有命令为只读查询，可在普通 PowerShell 中运行。

## 1.1 现状检查（只读）

```powershell
# 系统版本、补丁级别
$os = Get-CimInstance Win32_OperatingSystem
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
[PSCustomObject]@{
  Caption = $os.Caption; Build = "$($cv.CurrentBuild).$($cv.UBR)"
  DisplayVersion = $cv.DisplayVersion; ReleaseId = $cv.ReleaseId
  EditionID = $cv.EditionID; InstallDate = $os.InstallDate; Arch = $os.OSArchitecture
}

# 硬件
Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors
Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model, @{n='RAM_GB';e={[math]::Round($_.TotalPhysicalMemory/1GB,1)}}
Get-CimInstance Win32_VideoController | Select-Object Name, DriverVersion

# TPM / Secure Boot / 启动方式
Get-CimInstance -Namespace root\cimv2\security\microsofttpm -ClassName Win32_Tpm |
  Select-Object IsEnabled_InitialValue, IsActivated_InitialValue, SpecVersion
try { Confirm-SecureBootUEFI } catch { "SecureBoot query: $($_.Exception.Message)" }
(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name PEFirmwareType).PEFirmwareType

# 磁盘与分区（MBR/GPT、活动分区、可用空间）
Get-Disk | Select-Object Number, FriendlyName, PartitionStyle, @{n='GB';e={[math]::Round($_.Size/1GB,1)}}, BusType, IsBoot, IsSystem
Get-Partition | Select-Object DiskNumber, PartitionNumber, DriveLetter, Offset, Size, IsActive, IsBoot, IsSystem, Type
Get-Volume | Where-Object DriveLetter | Select-Object DriveLetter, FileSystemLabel, FileSystem,
  @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}}, @{n='FreeGB';e={[math]::Round($_.SizeRemaining/1GB,1)}}

# 加密（BitLocker 若开启，转分区表前必须处理）
manage-bde -status
```

参考判定：

| 检查项 | 要求 | 本例实测 |
|---|---|---|
| CPU | 在微软 Win11 支持列表（Intel 8 代 / AMD Zen2 及以上） | Intel 12 代，满足 |
| 内存 | ≥ 4 GB（建议 8 GB+） | 16 GB |
| 固件 | UEFI（可关 CSM）+ TPM 2.0 + Secure Boot 能力 | 主板支持 UEFI/Secure Boot，TPM 2.0 存在（Intel PTT） |
| 分区表 | GPT（需 MBR → GPT 转换）+ EFI 分区 | 单盘 MBR，3 个主分区，C 为活动+系统+引导分区 |
| C 盘空间 | 微软最低约 20 GB；**建议 ≥ 30 GB**（够覆盖 `Windows.old` 生成与更新展开） | 仅 5.9 GB → 必须先清理（见 03） |
| 授权 | 需与目标版本匹配的企业版许可（KMS/MAK/订阅） | 企业版 LTSC KMS，升级后 `slmgr /ato` 可续期 |
| 拦路软件 | 不兼容的虚拟机 / 杀软 | 示例：VirtualBox 6.1.4（与 Win11 不兼容，需卸载并清残留）、VMware Workstation 17.x、第三方杀软（升级 setup 前退出） |

## 1.2 路线对比（关键）

| 路线 | 保留应用 | 要做的磁盘/固件工作 | 结论 |
|---|---|---|---|
| **原地升级到 企业版 LTSC 2024 正式版 ISO** | ✅ 可勾“保留个人文件和应用” | MBR2GPT + BIOS | **采用** |
| 原地升级到 2021 中间版再升 2024 | ✅ | 同上，且要清两次 `Windows.old` | 仅当 2024 `setup` 被拒时兜底 |
| 消费者版 ISO（如 26H2 Client） | ❌ 列表只有家庭/专业/教育版，选任一都是“降级” | 同上 | 不可用（企业版→专业版不允许保留应用） |
| 评估版 ISO（Evaluation Center 的 LTSC 2024 评估版） | ❌ 官方不支持升级保留；90 天后需重装 | 同上 | 只适合虚拟机试玩，不可作为日常主力 |
| U 盘全新安装（只格式化 C） | ❌ 全部重装重配 | **仍需 MBR2GPT + BIOS**；在安装界面 `diskpart clean` 会清整块盘 | 不划算，仅在前者反复失败时考虑 |

> 结论：LTSC 2019（EnterpriseS）→ LTSC 2024（EnterpriseS）是**同一 SKU 家族的原地升级**，也是唯一能“保留全部软件和配置”的正路。实测**可以直接一步到位**，不必先经 LTSC 2021。

## 1.3 镜像获取与校验

- 正式版 **Windows 11 企业版 LTSC 2024** 镜像属于批量许可（VL）渠道：Visual Studio 订阅、单位/学校的 VLSC 或 Microsoft 365 管理中心“批量许可”。微软公开下载中心和评估中心**不提供正式版**。
- 下载后务必核对（公开的 VLSC/MSDN 校验值）：
  ```powershell
  Get-FileHash -Algorithm SHA256 'D:\Download\zh-cn_windows_11_enterprise_ltsc_2024_x64_dvd_cff9cd2d.iso'
  ```
  本次使用文件：`zh-cn_windows_11_enterprise_ltsc_2024_x64_dvd_cff9cd2d.iso`
  - 大小 5,287,520,256 字节（4.92 GB）
  - SHA-256 `2CB21649590C8CF770CD93556596DFF4FD800F24D267A9BE9D9CE0EE9E03F5AC`
  - 内容为 `sources\install.wim`（4.4 GB，2024-09 构建）+ `boot.wim`，语言 zh-CN
- 校验通过后，可选在虚拟机里先挂载看一眼 `setup.exe` 的“选择映像”列表是否含 **Windows 11 企业版 LTSC 2024**（注意不要选到 IoT 版，除非你确实需要 IoT）。

## 1.4 提前准备

1. 一个可用的管理员 PowerShell 窗口（Win10 需在开始按钮右键选 **Windows PowerShell(管理员)**）。
2. 下载好安装 ISO，放在空间充足的盘。
3. 确认 C 盘可用空间（不足先按 [03](03-pre-upgrade-cleanup.md) 清理）。
4. 记录 `slmgr /dlv`、已装软件清单、BIOS 当前设置截图等，供事后核对。
5. 计划好升级当日的时间窗口：升级过程会关闭所有程序并重启 2–3 次，期间不要断电。
