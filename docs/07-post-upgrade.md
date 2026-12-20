# 07 · 升级之后：补丁、空间回收、激活与驱动

进到 LTSC 2024 桌面后，还有四件事：多轮累积更新 → 激活 → 驱动补齐 → 扩展回退窗口。

## 7.1 先把回退窗口从 10 天延长到 60 天

Windows 11 原地升级默认只给 **10 天**“返回”（设置 → 系统 → 恢复）。用 DISM 改成 60 天：

```powershell
DISM /Online /Set-OSUninstallWindow /Value:60
DISM /Online /Get-OSUninstallWindow
```

- 有效期 60 天（最大 60）。**期间绝不能删除 `C:\Windows.old`**，否则“返回”永久失效。
- 后续已验证设置保存在注册表：`HKLM\SYSTEM\Setup\UninstallWindow = 60`、`UninstallActive = 1`。
- 若后续再跑 DISM 该命令可能报 **Error 1638 / Error 10**（因为已经设过、或系统正处于待完成更新状态），不是故障，读注册表确认值仍是 60 即可。

## 7.2 激活（企业版 KMS 客户端）

升级后系统从 `EnterpriseS` 的老版本换到新版本，原激活不继承，`LicenseStatus` 会是 `5`（通知/未激活）：

```powershell
cscript //nologo C:\Windows\System32\slmgr.vbs /ato
# 查询状态
Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationId='55c92734-d682-4d71-983e-d6ec3f16059f'" |
  Select-Object Name, Description, LicenseStatus, GracePeriodRemaining, PartialProductKey
```

- 升级后安装的密钥通常已经是 LTSC 2024 的 KMS 客户端密钥（GVLK），只要原 KMS 主机可解析且支持 KMS 6.x 即可直接激活（本例 180 天 `Licensed`）。
- 需要换密钥时：`slmgr /ipk <GVLK 或 MAK> ` → `slmgr /ato`。
- **不要在公开仓库/截图里泄露自己的 KMS 主机地址或 MAK 密钥**。

## 7.3 多轮累积更新（暴风雪式）

LTSC 2024 的初始镜像是 2024-09 的 `26100.1742`；原地升级后要用 Windows Update 连续补到当月最新。**关键：每装一轮都会把 WinSxS 和缓存顶上去，必须先回收空间再跑下一轮**，否则会失败。

本例的四轮（`scripts/04-post-upgrade-maintenance.ps1` 可自动做软件更新轮 + 驱动轮）：

| 轮 | 内容 | 结果 | 装后空间 / WinSxS |
|---|---|---|---|
| 1 | `KB5043080`（24H2 **检查点累积更新**，后续 LCU 的前置）、`KB5007651`（Windows 安全平台）、`KB5137282`（.NET） | 需重启；重启后仍显示 1742 | 26.8 → 25.0 GB |
| 2 | `2026-09 安全更新 KB5129195`（升到 26100.9457） | 需重启 | 25.0 → 15.0 GB（WinSxS 暴涨到 17 GB） |
| 回收 | `StartComponentCleanup` + 清缓存 | 释放约 4 GB | 16.9 → 20.5 GB（清 DO 缓存 5.7 GB） |
| 3 | `2026-12 安全更新 KB5143579`（26100.10251） | 需重启 | 20.5 → 12.6 GB，WinSxS 22.3 GB |
| 回收 | `StartComponentCleanup` 3.9 分钟 + 缓存 | 12.6 → **21.7 GB**，WinSxS 12.3 GB | Space OK |
| 4 | 软件更新 `found updates: 0` → 自动进驱动更新 | 装 8 个驱动（见下），无须重启 | 21.7 → 16.2 GB |

**空间回收命令**（管理员）：

```powershell
DISM /Online /Cleanup-Image /StartComponentCleanup

# WU 下载缓存
Stop-Service wuauserv -Force
Remove-Item C:\Windows\SoftwareDistribution\Download\* -Recurse -Force -ErrorAction SilentlyContinue
Start-Service wuauserv

# 传递优化缓存（常有好几个 GB，必须先停服务）
Stop-Service DoSvc -Force
Remove-Item 'C:\Windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache\*' -Recurse -Force -ErrorAction SilentlyContinue
Start-Service DoSvc

Remove-Item C:\Windows\Temp\*, $env:TEMP\* -Recurse -Force -ErrorAction SilentlyContinue
```

> 提示：`StartComponentCleanup` 在刚装完 LCU 后通常几分钟即可（3–4 分钟），在大更新前可能要半小时以上；`/ResetBase` 会彻底删旧版本备份（不可卸载已装更新），升级稳定前不建议。

## 7.4 驱动：WU 驱动轮 + Intel 芯片组两件套

第 4 轮 WU 的**驱动更新**会自动装一批（本例 8 个：显卡驱动、有线网卡、外设、Intel 管理引擎/系统组件等），无需重启。但两个设备依旧带黄色感叹号：

| 设备 | 硬件 ID | 实际含义 |
|---|---|---|
| `PCI 设备` | `PCI\VEN_8086&DEV_7AA4` | **Intel(R) SPI (flash) Controller - 7AA4**（Alder Lake PCH-S） |
| `SM 总线控制器` | `PCI\VEN_8086&DEV_7AA3` | **Intel(R) SMBus - 7AA3** |

设备管理器里的描述来自旧名称；它们属于 **AlderLakePCH-S** 芯片组，Windows Update 驱动轮不一定推送（或因只装了 `...LPSS.inf` 子包而缺了系统包）。

### 手动补装（Microsoft Update Catalog 路线，无需整包驱动工具）

1. 打开 <https://www.catalog.update.microsoft.com>，**按硬件 ID 搜索** `PCI\VEN_8086&DEV_7AA4`（或 `7AA3`）。
2. 找到 **`INTEL - System - 10.1.37.7`**（适用 **Windows 11 Client 24H2 and later**）之类的条目，点进详情确认 `Driver Model` 列表里有 `Intel(R) SMBus - 7AA3` 与 `Intel(R) SPI (flash) Controller - 7AA4`。
3. 下载得到约 20 KB 的 `.cab` → 解压（7-Zip）得到 `AlderLakePCH-SSystem.inf`、`AlderLakePCH-SSystemLPSS.inf`、`AlderLakePCH-SSystemNorthpeak.inf`、`alderlakepch-s.cat`。
4. 管理员执行：
   ```powershell
   pnputil /add-driver "D:\Download\intel-chipset-10.1.37.7\AlderLakePCH-SSystem.inf" /install
   pnputil /scan-devices
   ```
   返回码 **3010** 表示已安装、需重启完成绑定。重启后设备名变为 `Intel(R) SMBus - 7AA3`、`Intel(R) SPI (flash) Controller - 7AA4`，问题设备清零。也可直接运行本仓库脚本：
   ```powershell
   .\scripts\07-fix-intel-chipset.ps1 -InfPath 'D:\Download\intel-chipset-10.1.37.7\AlderLakePCH-SSystem.inf'
   ```
5. 这类芯片组 INF 是 `Needs_NO_DRV` 风格（不含 `.sys` 文件，只负责把设备正确命名并解除 Code 28），属于现代 Intel 平台的**正常形态**，不必怀疑少装了驱动。

> 替代方案：Intel 官网「Chipset INF Utility / Intel Chipset Device Software」`SetupChipset.exe`（约 100 MB，支持 Win11 x64，含 AlderLakePCH-S 目录），或主板厂商（H610 等）支持页的芯片组驱动包。同样以管理员运行。

## 7.5 验收清单

```powershell
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
"build = $($cv.CurrentBuild).$($cv.UBR)"                               # 26100.10251
(Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationId='55c92734-d682-4d71-983e-d6ec3f16059f'" | Select-Object -First 1).LicenseStatus   # 1
Get-PnpDevice -PresentOnly | Where-Object { $_.Status -ne 'OK' -and $_.Status -ne 'Unknown' }   # 空
(Get-ItemProperty 'HKLM:\SYSTEM\Setup').UninstallWindow               # 60
Test-Path 'C:\Windows.old'                                             # True
"C: free = {0:N2} GB" -f ((Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'").FreeSpace/1GB)  # 18.9
(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -Name UEFISecureBootEnabled).UEFISecureBootEnabled  # 1
```
