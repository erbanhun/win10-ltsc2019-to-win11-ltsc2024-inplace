# 04 · 升级前：把 LTSC 2019 打到最终补丁级

LTSC 2019 是 1809 分支。本例起点是 **17763.316（2019-02 的补丁级别）**，已 7 年没更新——老的服务堆栈与过期的累积更新状态会显著增加 `setup` 中途失败的几率。建议先把 1809 补到 2026-12（`17763.9625`）再升级。

## 4.1 升级前要做的准备

1. **卸载与 Win11 不兼容的软件**。本例是 `VirtualBox 6.1.4`：
   - 控制面板正常卸载后，仍有残留：服务 `VBoxNetAdp`（运行中）与驱动 `VBoxNetAdp6.sys`、`VBoxNetLwf.sys`。
   - 管理员清理：
     ```cmd
     sc stop VBoxNetAdp & sc delete VBoxNetAdp
     del C:\Windows\System32\drivers\VBoxNetAdp6.sys
     del C:\Windows\System32\drivers\VBoxNetLwf.sys
     ```
     （若被占用，用 `PendingFileRenameOperations` 登记重启后删，或重启后再删。）
   - **注意**：某些安卓模拟器（如 MuMu）自带 `mumuvmmnetlwf.inf` 类驱动，文件名带 `VBox` 前缀但属于模拟器自身，不要误删；只清 `VBox*` 自己的。
   - VMware Workstation 升级到 17.x（本例已是 17.6.3）。
2. 第三方杀软（本例为火绒）**补丁阶段可照常运行**，到真正跑 `setup.exe` 与 `mbr2gpt /convert` 前再退出。
3. 关闭/处理“更新保护”类工具，并确认系统里没有遗留的“禁用更新”策略（如后文 [08](08-tweaks-and-update-policy.md) 提到的 `SetDisableUXWUAccess`、`NoAutoUpdate`）。

## 4.2 用脚本批量做 Windows Update

`scripts/04-post-upgrade-maintenance.ps1` 里的 `Run-WU` 函数也适用于 1809：通过 COM 接口 `Microsoft.Update.Session` 搜索 `IsInstalled=0 and Type='Software' and IsHidden=0`，逐批下载、安装，并根据 `RebootRequired` 提示重启。

本例的实际波浪（每轮之间重启，再跑一次直到 `found updates: 0`）：

| 轮次 | 找到的更新 | 结果 |
|---|---|---|
| 第 1 轮（17763.316） | 6 个：`KB4577586`（移除 Flash）、`KB4589208`、`KB5012170`（Secure Boot DBX 安全更新）、`KB890830`、.NET 累积 `KB5139772`、**`2026-09 累积更新 KB5122876`** | 安装成功（result code 3 = 需重启），14 分钟，重启后 17763.9245 |
| 第 2 轮 | `2026-12 累积更新 KB5143582` | 安装成功，重启后 17763.9625 |
| 第 3 轮 | `found updates: 0` | 完成 |

> `KB5122876` / `KB5143582` 编号随月份变化，你执行时的具体 KB 可能不同；重点是循环到 0。

## 4.3 空间过山车：这是正常现象

| 时刻 | C 盘可用 | WinSxS | 说明 |
|---|---|---|---|
| 补丁前 | 29.9 GB | 6.8 GB | — |
| 第 1、2 轮补丁 + 重启后 | **16.2–17.1 GB** | **16.4 GB** | 新旧组件并存 + `SoftwareDistribution\Download` 1 GB + 日志等；属正常膨胀 |
| `DISM /StartComponentCleanup` 后 | 23.8 GB | 8.3 GB | 单独跑这次用了 **58 分钟**（组件越多越慢）；不要关窗口 |
| 清 WU 下载缓存、DO 缓存等 | ~24.8 GB | 8.3 GB | 清 `SoftwareDistribution\Download` 1.0 GB |
| 运行 `cleanmgr` 勾选项（更新清理等 7 类） | ~22.2 GB | — | 本例耗时异常长（挂了整夜），之后继续用 DISM/手动清到 26.1 GB |
| 清 Chrome 端侧模型（用户手动删 4.1 GB）等 | — | — | 与补丁无关的空间波动：浏览器可能把 4 GB 端侧模型又下回来（见 [03](03-pre-upgrade-cleanup.md)） |
| 清卷影副本 3.3 GB | **29.9 GB** | 8.3 GB | 准备进入 MBR2GPT |

**教训**：
- 打完补丁 C 盘一定会先变少，随后靠 `StartComponentCleanup` + 清更新缓存回来。**别手动删 WinSxS**。
- `cleanmgr /sagerun` 在无人看管的窗口里可能挂很久，不如直接用 DISM + 手动清缓存 + `磁盘清理` 界面勾“Windows 更新清理/传递优化文件/临时文件”。
- 22000 系/1809 的 `StartComponentCleanup` 会很慢，安排在不忙的时候跑。

## 4.4 该阶段结束时的验收

```powershell
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
"build = $($cv.CurrentBuild).$($cv.UBR)"          # 期望 17763.9xxx
"C: free = {0:N2} GB" -f ((Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'").FreeSpace/1GB)
# 期望 >= 25 GB（本例 29.9 GB），且 WU 搜索 done
```
