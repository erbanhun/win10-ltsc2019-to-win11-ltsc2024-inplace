# Windows 10 LTSC 2019 → Windows 11 企业版 LTSC 2024 原地升级实录

不重装系统、保留全部软件与配置，把一台 **MBR + Legacy 引导** 的 Windows 10 企业版 LTSC 2019 原地升级成 **UEFI + GPT + Secure Boot** 的 Windows 11 企业版 LTSC 2024。这里记录的是整套真实操作流程、命令、脚本、耗时与踩过的坑，供有同样需求的用户参考。

> 文中所有个人身份信息（用户名、机器名、域名、KMS 主机、序列号、产品密钥、文件路径中的账户名）均已移除或替换为占位符。示例环境仅保留硬件平台级别描述。

---

## 一、最终结果

| 项目 | 升级前 | 升级后 |
|---|---|---|
| 系统 | Windows 10 企业版 LTSC 2019（1809，`17763.316`） | **Windows 11 企业版 LTSC 2024**（24H2，`26100.10251`，2026-12 补丁级别） |
| 版本标识 | `EditionID=EnterpriseS` | `EditionID=EnterpriseS` |
| 固件 / 分区表 | Legacy BIOS + **MBR**，3 个主分区 | **UEFI** + **GPT**（新增 98 MB EFI 系统分区），CSM 关闭，**Secure Boot 启用**，TPM 2.0（Intel PTT） |
| 磁盘 | 单块 1 TB NVMe（约 954 GB），C 100 GB / D 427 GB / E 427 GB | 同左，盘符与数据不变 |
| 激活 | KMS 客户端（VOLUME_KMSCLIENT，180 天） | 同一 GVLK，升级后 `slmgr /ato` 恢复 `Licensed`（180 天自动续期） |
| 应用与配置 | — | **全部保留**（Office、浏览器、开发工具、即时通讯、交易终端等，无需重装） |
| C 盘可用 | 5.9 GB | 清理后升级前 29.9 GB → 升级后 18.9 GB（回退窗口期）→ 清 `Windows.old` 后约 41 GB |
| 回退手段 | — | ① setup 自动回滚；② **60 天**“返回”（`Windows.old` 约 22.9 GB）；③ C 盘分区镜像 + 1 MiB 原始 MBR 备份 |

**耗时**：清理/备份/补丁/转换/升级/多轮补丁/精简，累计约 1 天（含下载与等待，多数步骤可离开；实际人工操作约 1–2 小时）。

---

## 二、路线选择

| 路线 | 能否保留应用 | 评价 |
|---|---|---|
| **原地升级到 Windows 11 企业版 LTSC 2024 正式版 ISO** | ✅ 可保留全部个人文件和应用 | **本次采用**。官方支持同 SKU 家族升级；LTSC 2019 → LTSC 2024 可直接一步完成（不必先到 2021） |
| 原地升级到 26H2 消费者版 ISO | ❌ 镜像内无“企业版”，只能选专业版等 → 属于降级，`setup` 只允许“保留个人文件” | 只能半重装；不可用于保留软件的目标 |
| 原地升级到 LTSC 2024 **评估版** ISO（Evaluation Center） | ❌ 官方明确不支持“升级旧系统并保留应用” | 90 天后强制措施（黑屏、每小时关机），不能转正式版；只适合虚拟机试玩 |
| U 盘全新安装（仅格式化 C） | ❌ | 仍需先 MBR2GPT、先备份；装完要重装约几十个软件与配置，并不更省事 |
| 走 LTSC 2019 → LTSC 2021 → LTSC 2024 两跳 | ✅ | 仅在 `setup` 拒绝直接升级时作为兜底；本次未用到 |

关键前置条件（缺一不可）：**TPM 2.0 可用**、CPU 在支持列表内、**至少 4 GB 内存**、C 盘可用空间足够（官方最低约 20 GB，建议 ≥30 GB）、**UEFI + GPT + Secure Boot**（Win11 正式安装要求）、有效的企业版授权。

---

## 三、整体流程

```mermaid
flowchart TD
    A["1 评估：版本/硬件/TPM/分区/激活"] --> B["2 清理 C 盘：缓存/更新包/卷影副本"]
    B --> C["3 备份：分区表 1MiB + C 分区镜像 + 记录导出"]
    C --> D["4 升级前补丁：LTSC 2019 打到最终补丁级"]
    D --> E["5 MBR2GPT: validate -> convert"]
    E --> F["6 BIOS: CSM off / UEFI Only / Secure Boot / Intel PTT"]
    F --> G["7 挂载 LTSC 2024 ISO -> setup.exe 保留个人文件和应用"]
    G --> H["8 升级后：多轮累积更新 + 每轮回收空间"]
    H --> I["9 驱动补齐 + 激活 + 回退窗口延至 60 天"]
    I --> J["10 精简与 Windows Update 策略（可选）"]
    J --> K["11 稳定使用 -> 60 天后清理 Windows.old 与旧镜像"]
```

---

## 四、实际时间线

| 时间 | 阶段 | 耗时 | 说明 |
|---|---|---|---|
| 前几天 | 存量清理 | — | 用户先把 C 盘 5.9 GB 清到约 15 GB，本指南里的清理又实际腾出约 13 GB（清到 29.9 GB） |
| D0 23:14 → D1 00:14 | 备份 | 约 1 小时 | 1 MiB 分区表备份 + `wbadmin` 尝试失败 + 改用 DiskGenius 做 C 分区镜像（32 GB） |
| D0 23:30 | 升级前准备 | 10 分钟 | 卸载 VirtualBox 6.1.4 并清其驱动残留；确认 VMware 已是 17.x |
| D1 00:16 → 00:57 | Windows Update 打 LTSC 2019 补丁 | 约 40 分钟 | 3 轮更新 + 2 次重启（`17763.316` → `9625`） |
| D1 01:00 → 01:58 | 补丁后回收空间 | 约 1 小时 | `DISM /StartComponentCleanup`（WinSxS 16.42 → 8.31 GB） |
| D1 09:00 | 空间回收收尾 | 20 分钟 | 清 `SoftwareDistribution`、传递优化缓存、Temp、卷影副本（+3.3 GB），总计回到 29.85 GB |
| D1 09:15 | **MBR → GPT** | 44 秒 | `mbr2gpt /validate` 通过后 `/convert` 成功 |
| D1 09:30 | 改 BIOS | 5 分钟 | 关 CSM、UEFI Only、开 Secure Boot（恢复出厂密钥）、确认 Intel PTT；进系统 `msinfo32` 验证 UEFI + 安全启动启用 |
| D1 09:45 → 11:16 | **原地升级** | 约 1.5 小时 | 挂载 `zh-cn_windows_11_enterprise_ltsc_2024_x64_dvd_*.iso` → `setup.exe` → 选“保留个人文件和应用” → 自动重启 2–3 次 → 26100.1742 |
| D1 11:23 → 12:32 | 升级后多轮更新 | 约 70 分钟 | `KB5043080`（检查点）→ `KB5129195`（2026-09）→ `KB5143579`（2026-12，26100.10251）；每次重启后回收空间 |
| D1 12:40 | 芯片组驱动补齐 | 2 分钟 | Intel SMBus 7AA3 / SPI 7AA4（`Needs_NO_DRV` INF）→ 设备管理器无异常 |
| D1 12:50 | 精简与 WU 策略 | 10 分钟 | 低风险隐私/推荐项关闭 + 自动更新改为“下载并通知安装” |
| D1 12:59 | 重启验证 | — | 全部生效；保留 `Windows.old` 60 天 |

---

## 五、十条最值得记的经验

1. **先清空间再谈升级**：别等 `setup` 报错。`Windows.old`、WinSxS 回滚副本、WU 缓存、传递优化缓存、浏览器/IDE/包管理器缓存的量级远超直觉。
2. **`wbadmin` 在 MBR + 混合固件环境会误判卷**（把 C 盘报成 `EFI System Partition`，或抱怨“备份存储位置无效”），改用 DiskGenius/傲梅做**分区镜像**，别反复调参数浪费时间。
3. **MBR2GPT 之前先备份 1 MiB 原始磁盘头**（MBR + 分区表），并用可校验的镜像做全分区备份——这两样是分区表级事故的唯一解药。
4. **LTSC 2019 补丁要打满再升级**：2019 年停更的服务堆栈容易出现升级尴尬；1809 到 `17763.9625` 后再转版本最稳。
5. **每装一轮累积更新，空间会先“膨胀”**（WinSxS、DO 缓存、WU 下载），装完要 `DISM /StartComponentCleanup` + 清缓存，否则下一轮会卡在空间不足。
6. **`mbr2gpt /convert` 完成后必须先改 BIOS（CSM off / UEFI Only / Secure Boot / PTT）再重启进系统**，否则引导报错；改完用 `msinfo32` 和 `tpm.msc` 验证。
7. **升级 ISO 要选对版本**：企业版 LTSC 只能用带 `Enterprise LTSC` 的批量许可 ISO；消费者版（Consumer Editions）里没有企业版，选任何一项都是降级、不能保留应用；**Evaluation 版不是升级目标**。
8. **升级后先 `slmgr /ato` 激活，再 `DISM /Online /Set-OSUninstallWindow /Value:60` 把“返回”窗口从 10 天延长到 60 天**，且 60 天内绝不清 `Windows.old`。
9. **Win11 24H2 多轮更新后仍可能缺 Intel 芯片组设备**（`PCI\VEN_8086&DEV_7AA3/7AA4` 报 Code 28）：WU 不一定会推，需要从 Microsoft Update Catalog 或 Intel Chipset Device Software 补装（此类 INF 为 `Needs_NO_DRV` 风格，只命名设备，并非缺驱动文件）。
10. **自动更新不必关**：企业版 LTSC 没有功能更新打扰，应保留补丁通道，只做“可控化”（`AUOptions=3` 自动下载通知安装 + 禁止自动重启 + `ExcludeWUDriversInQualityUpdate=1` 不推驱动）。检查前先确认没有旧的“禁用 Windows Update”策略残留（如 `SetDisableUXWUAccess=1`）。

---

## 六、目录

| 文件 | 内容 |
|---|---|
| [docs/01-assessment-and-plan.md](docs/01-assessment-and-plan.md) | 升级前置条件核查命令、路线选择、镜像校验 |
| [docs/02-backup.md](docs/02-backup.md) | 最低限度备份方案：分区表 1 MiB + C 分区镜像 + 记录导出 + 还原说明 |
| [docs/03-pre-upgrade-cleanup.md](docs/03-pre-upgrade-cleanup.md) | 清理空间的方法与实测数据（含 Chrome 端侧模型、卷影副本等） |
| [docs/04-patch-level.md](docs/04-patch-level.md) | LTSC 2019 升级前补丁与补丁后空间回收 |
| [docs/05-mbr2gpt-and-firmware.md](docs/05-mbr2gpt-and-firmware.md) | MBR2GPT 校验/转换 + BIOS 设置 + 验证 |
| [docs/06-inplace-upgrade.md](docs/06-inplace-upgrade.md) | 用 LTSC 2024 ISO 跑 `setup.exe` 的所有选项与坑 |
| [docs/07-post-upgrade.md](docs/07-post-upgrade.md) | 升级后多轮补丁、回收、激活、驱动补齐 |
| [docs/08-tweaks-and-update-policy.md](docs/08-tweaks-and-update-policy.md) | Win11 低风险关闭项清单 + Windows Update 可控化策略 |
| [docs/09-rollback-and-pitfalls.md](docs/09-rollback-and-pitfalls.md) | 回退三层方案、60 天后清理、常见报错速查表 |
| [scripts/00-backup-partition-table.ps1](scripts/00-backup-partition-table.ps1) | 读取物理盘前 1 MiB（MBR+分区表）并校验、导出分区布局 |
| [scripts/01-preflight-check.ps1](scripts/01-preflight-check.ps1) | 只读体检脚本（系统/TPM/安全启动/磁盘/空间） |
| [scripts/02-reclaim-space.ps1](scripts/02-reclaim-space.ps1) | 空间回收脚本（DISM 组件清理 + WU/DO/Temp 缓存） |
| [scripts/03-mbr2gpt.ps1](scripts/03-mbr2gpt.ps1) | MBR2GPT 交互脚本（先 validate，手输 YES 才 convert） |
| [scripts/04-post-upgrade-maintenance.ps1](scripts/04-post-upgrade-maintenance.ps1) | 升级后维护脚本（回退窗口 60 天 + 激活 + WU 多轮更新 + 驱动搜索） |
| [scripts/05-wu-policy.ps1](scripts/05-wu-policy.ps1) | Windows Update 可控化策略（自动下载通知安装 / 不推驱动 / 清旧禁用策略），`-Revert` 可还原 |
| [scripts/06-win11-tweaks.ps1](scripts/06-win11-tweaks.ps1) | Win11 低风险精简（遥测/搜索联网/推荐/位置/DO/Edge/视觉/可选服务），`-Revert` 可还原 |
| [scripts/07-fix-intel-chipset.ps1](scripts/07-fix-intel-chipset.ps1) | 安装 Intel 芯片组 INF，修复 `PCI 设备`/`SM 总线控制器` Code 28 |

---

## 七、脚本使用约定

- 全部脚本需 **Windows PowerShell 5.1+**。除 `01-preflight-check.ps1` 外均需**以管理员身份**在“Windows PowerShell(管理员)”或管理员终端中运行。
- `01-preflight-check.ps1` 为只读体检，普通 PowerShell 即可运行（TPM 明细与 BitLocker 状态需管理员权限才能读取，脚本会给出提示）。
- 多半脚本会写日志或备份文件（脚本所在目录）；涉及注册表/服务的脚本请先看对应文档说明，并保留生成 `*-backup.json` 以便 `-Revert`。
- 运行环境：Windows 10 1809 及以上 / Windows 11；部分脚本仅针对“企业版 LTSC 2024 原地升级”场景。

---

## 八、免责声明

本仓库记录的是特定环境下的操作经验（示例环境：Intel 12 代平台 + 1 TB NVMe 单盘 + MBR + Intel PTT + KMS 批量授权）。**固态硬盘、分区表转换、镜像还原等操作具有不可逆风险**。请务必先完成分区表与分区镜像备份并确认可用，再执行任何写操作。因照搬本指南导致的数据丢失或系统损坏，作者不承担责任。

License: [MIT](LICENSE)
