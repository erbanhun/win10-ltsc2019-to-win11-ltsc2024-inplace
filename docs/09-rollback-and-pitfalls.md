# 09 · 回退方案与踩坑速查

## 9.1 回退三层（从轻到重）

| 层级 | 触发时机 | 方法 | 代价 / 前提 |
|---|---|---|---|
| **① setup 自动回滚** | 升级 / 补丁安装过程中失败 | Windows 自动进入“正在还原以前的 Windows 版本”，等它完成回到原系统 | 无损；不要断电、不要强行关机 |
| **② 60 天“返回”** | 升级成功后使用中发现不兼容 | 设置 → 系统 → 恢复 → **返回**（或 `DISM /Online /Initiate-OSUninstall`、WinRE → 疑难解答 → 高级选项 → 卸载更新/卸载最新功能更新） | 需原账户密码；`C:\Windows.old` 完整且未被清；**默认 10 天**，用 `DISM /Online /Set-OSUninstallWindow /Value:60` 可延至 60 天；升级后新装的软件/改的设置可能丢失，个人文件保留 |
| **③ 整分区镜像还原** | 超过回退窗口、或 ② 失效、系统无法启动 | 用备份：`C-drive.pmf` 还原 C 分区；分区表损坏时结合 `disk0-MBR-first1MiB.bin` 与 DiskGenius（必要时 BIOS 改回 CSM） | 回到升级前状态；需要之前做的镜像备份 |

**60 天后清理 `Windows.old`**：设置 → 系统 → 存储 → 临时文件 → 勾选“以前的 Windows 安装” → 清理（或 `cleanmgr` 同项）。也可用 `DISM /Online /Cleanup-Image /StartComponentCleanup`。清掉后 C 盘约多出 22–23 GB；**清掉后无法再“返回”**。

> 另外 `$WINDOWS.~BT` / `$WINDOWS.~WS` 等升级临时目录在成功后会自动清掉，不必手删。

## 9.2 报错/异常速查表

| 现象 | 原因 | 处理 |
|---|---|---|
| `wbadmin` 报“指定用于备份的其中一个卷无效…或为只读卷”/“备份存储位置无效” | MBR + 混合固件使 wbAdmin 把 NTFS 的 C 盘当成了 EFI 系统分区；页面文件在另一卷让 `-allCritical` 冲突 | 放弃 wbAdmin，改用 DiskGenius / 傲梅做分区镜像（[02](02-backup.md)） |
| 升级前 C 盘可用空间突然少了几 GB，`WinSxS` 从 8 GB 涨到 16–22 GB | 累积更新展开 + 旧组件备份待清理 | `DISM /Online /Cleanup-Image /StartComponentCleanup`，清 WU/DO 缓存（[04](04-patch-level.md)、[07](07-post-upgrade.md)） |
| `StartComponentCleanup` 跑了 1 小时 | 老系统或刚装大更新后组件多 | 正常，别关窗口；后续再跑通常只需几分钟 |
| 删完文件/缓存，C 盘空间没变 | 被移到了回收站（或工具留了“撤销备份”）；删到被占用文件 | 清空回收站；被占用文件重启后再清或关闭对应程序；检查 `.workbuddy` 等工具的会话备份/撤销目录 |
| 清完 Chrome 端侧模型 4 GB，隔天又满了 | Chrome 组件更新把 `OptGuideOnDeviceModel` 又下回来 | 加策略 `GenAILocalFoundationalModelSettings=1`（[03](03-pre-upgrade-cleanup.md)） |
| `cleanmgr /sagerun` 挂很久不结束 | 类别多、或窗口无人值守 | 用 `cleanmgr` 界面手动勾“Windows 更新清理/传递优化文件/临时文件”；或用 DISM + 命令行清缓存 |
| `DISM /Online /Set-OSUninstallWindow` 报 `Error 1638` / `Error 10` | 系统有待完成的更新，或已设过该值 | 先完成重启再看；或直接查 `HKLM\SYSTEM\Setup\UninstallWindow` 是否为 60 |
| WU 一直“检查更新”卡住/找得很少 | 旧策略 `NoAutoUpdate=1` / 禁用 WU 的残留；`SetDisableUXWUAccess=1` 会让设置页不可用 | 删 `SetDisableUXWUAccess`，按 [08](08-tweaks-and-update-policy.md) 设 `NoAutoUpdate=0` + `AUOptions=3` |
| `mbr2gpt /validate` 失败 | 分区数量/布局不符、有 BitLocker、磁盘尾部空间不足、分区类型非基本 | 看 `mbr2gpt` 输出逐条解决；**校验失败不会改盘** |
| `mbr2gpt /convert` 成功后重启黑屏/直接进 BIOS | 还没切 UEFI（CSM 未关、启动顺序无 Windows Boot Manager） | 进 BIOS 关 CSM → UEFI Only → Boot 首位选 Windows Boot Manager（[05](05-mbr2gpt-and-firmware.md)） |
| 升级后“选择映像”页只有家庭版/专业版等 | 用了消费者版 ISO | 换带 **Enterprise LTSC 2024** 的 VL 版 ISO；关掉当前 setup 不会改系统 |
| 用 Evaluation Center 的 LTSC 2024 评估版当升级目标 | 评估版不支持保留应用升级、90 天到期强行限制、不能转正式版 | 别用；只适合虚拟机试玩 |
| 升级后未激活（LicenseStatus=5） | 新 SKU 不继承旧激活 | `slmgr /ato`；确认 KMS 主机可达（[07](07-post-upgrade.md)） |
| 设备管理器两个黄色感叹号：`PCI 设备` + `SM 总线控制器` | 缺 Alder Lake PCH-S 芯片组 INF（`7AA4` SPI / `7AA3` SMBus） | 用 Update Catalog 抓 `INTEL - System - 10.1.37.7` 或 Intel Chipset Device Software；`pnputil /add-driver …inf /install`，返回 3010 重启（[07](07-post-upgrade.md)） |
| Intel 官网下载页面 403 / 打不开 | 地区 CDN 拦截等 | 用 Microsoft Update Catalog 按硬件 ID 搜，或主板厂商支持页的芯片组驱动包 |
| WU 自动装了一堆驱动 | WU 默认把驱动也算更新 | 如不想被推送：`ExcludeWUDriversInQualityUpdate=1`（[08](08-tweaks-and-update-policy.md)） |
| 注销后开始菜单/视觉改动没生效 | HKCU 项需要新会话 | 确认已**注销重登或重启**；或只重启 explorer |
| 某次把注册表改了两遍，还原备份是“改后值” | 脚本的备份文件被第二次运行覆盖 | 写脚本时加“备份已存在则不覆盖首次记录”的逻辑；或准备一份“恢复 Windows 默认值”的脚本（[08](08-tweaks-and-update-policy.md)） |

## 9.3 升级时间窗建议

- **升级前**：整段空闲时间（如晚上），确保中途不会断电/合盖/系统睡眠。
- **升级后 1–2 周**：不要删 `Windows.old`、不要做磁盘分区调整、不要重装驱动以外的系统组件；留意外设、远程桌面、睡眠唤醒、交易/行情等关键软件。60 天内随时可“返回”。
- **60 天后**：确认稳定 → 清 `Windows.old` → 释放约 22 GB；再考虑删除旧的 C 分区镜像（如果它是升级前 MBR 状态，回退窗口过了基本没有保留价值）。
