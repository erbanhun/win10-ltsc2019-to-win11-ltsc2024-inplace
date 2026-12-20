# 03 · 升级前清理 C 盘

原地升级需要 C 盘有足够可用空间（官方最低约 20 GB；**实践建议 ≥ 30 GB**，因为升级时 `Windows.old`、WinSxS、更新缓存会同时膨胀）。本例 C 盘 100 GB 初始仅剩 **5.9 GB**，清理后升到 **29.9 GB**。

> 原则：只删**缓存 / 临时 / 可重新生成**的内容；用户数据只迁移不删除；拿不准的不动。

## 3.1 常见可清理项与实测大小

| 类型 | 示例路径 | 实测 | 备注 |
|---|---|---|---|
| 包管理器/工具缓存 | `uv`、`npm-cache`、`pip`、`.gradle/caches`、`.cache`（puppeteer/huggingface 等） | 13+ GB | `uv cache clean` / `npm cache clean --force` / `pip cache purge`；`.gradle` 需先停 Gradle/Java 进程 |
| 浏览器端侧 AI 模型 | `...\Chrome\User Data\OptGuideOnDeviceModel\weights.bin` | 4.1 GB | “清除浏览数据”**不会**清它；见 3.3 |
| 浏览器缓存 | Chrome `Default\Cache`、`Code Cache`、`component_crx_cache`、`screen_ai`…… | 1–2 GB | 优先用浏览器内置“清除浏览数据” |
| 即时通讯/办公软件更新包 | 即时通讯客户端（典型：`update/update_downloading`）、办公套件（典型：`updatenew`） | 3+ GB | 关闭程序后删旧安装包目录 |
| 显卡着色器缓存 | `AppData\Local\NVIDIA\DXCache` | ~1 GB | 可删，游戏/驱动自动重建。部分文件被驱动占用属正常 |
| VS Code / Electron 应用缓存 | `Roaming\Code\Cache`、`CachedData`、`Crashpad`、`CachedExtensionVSIXs` | ~0.8 GB | 不要动 `User` 和 `agent-host` |
| 更新器残留 | `Local\*-updater\installer.exe` | ~1 GB | 可删 |
| 缩略图/图标缓存 | `Local\Microsoft\Windows\Explorer\thumbcache_*.db` | ~0.4 GB | explorer 占用，清理工具处理更稳 |
| 传递优化缓存 | `C:\Windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache` | 可达 5 GB | 需先停 `DoSvc` 服务再清 |
| Windows 更新下载缓存 | `C:\Windows\SoftwareDistribution\Download` | 1–2 GB | 停 `wuauserv` 后清空 |
| 系统旧组件回滚副本 | `C:\Windows\WinSxS`（`/StartComponentCleanup`） | 可达 8 GB | **只能**用 `DISM /Online /Cleanup-Image /StartComponentCleanup` |
| 卷影副本/还原点 | C 盘卷影副本存储 | 3.7 GB | `vssadmin list shadows` 查看，`delete shadows` 删除（清掉后无还原点，需靠镜像备份） |
| 系统临时目录 | `C:\Windows\Temp`、`…\Local\Temp`、`Prefetch` | 1–2 GB | 运行中的程序会锁部分文件，重启后可清更多 |
| 休眠/页面文件 | `hiberfil.sys` / `pagefile.sys` | 视配置 | 本例已关闭休眠、页面文件已移至 D 盘 |
| 旧系统副本 | `C:\Windows.old`、`C:\$WINDOWS.~BT` | 20+ GB | 升级**之前**若存在旧副本，可直接清理 |

**迁移而不是删除**：开发项目（如 `.venv` 3.8 GB、OCR 模型缓存等）、下载目录里的旧安装包 → 移到 D/E 盘或归档。

**清空回收站**：Windows 的删除先入回收站，不空等于没释放。

## 3.2 手动清理顺序（示例）

1. 先退出会锁文件的程序：浏览器、办公软件、即时通讯、杀软临时收起。
2. 删各软件自身的缓存/更新包（即时通讯、办公套件、社交/开发工具、网盘客户端等）。
3. 命令行清：
   ```powershell
   uv cache clean                     # 如果装了 uv
   npm cache clean --force
   pip cache purge
   ```
4. 系统侧（管理员）：
   ```powershell
   # 1) 停 WU 服务并清空下载缓存
   Stop-Service wuauserv -Force
   Get-ChildItem C:\Windows\SoftwareDistribution\Download -Recurse -Force | Remove-Item -Recurse -Force
   Start-Service wuauserv

   # 2) 传递优化缓存（先停服务）
   Stop-Service DoSvc -Force
   Get-ChildItem 'C:\Windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache' -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
   Start-Service DoSvc

   # 3) 临时文件
   Get-ChildItem C:\Windows\Temp, $env:TEMP -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

   # 4) 组件清理（耗时几分钟到一小时，别关窗口）
   DISM /Online /Cleanup-Image /StartComponentCleanup

   # 5) 清卷影副本（会删掉所有系统还原点，确认你已有镜像备份！）
   vssadmin delete shadows /for=C: /all /quiet
   ```
5. 清空回收站；若做了迁移，用 `robocopy /E /MOVE` 或资源管理器剪切，再确认原路径已空。

## 3.3 两个典型“大块头”的处理

### Chrome 端侧 AI 模型（4 GB，会被重新下载）

- 现象：`OptGuideOnDeviceModel\weights.bin` 4.07 GB、`OptGuideOnDeviceClassifierModel`、`optimization_guide_model_store` 等，清除浏览数据清不掉，删掉后还可能被组件更新重新拉回来。
- 处理：退出 Chrome → 删除这三个目录 → 加注册表策略阻止再下载：
  ```powershell
  New-Item 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Force | Out-Null
  New-ItemProperty 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Name GenAILocalFoundationalModelSettings `
    -PropertyType DWord -Value 1 -Force
  ```
  （`1` = 禁止下载端侧基础模型；改回 `0` 或删值即恢复。完全退出 Chrome 再打开生效。）

### 卷影副本 / 系统还原点

```powershell
vssadmin list shadows /for=C:          # 查看已用/分配/最大存储
vssadmin delete shadows /for=C: /all /quiet
```
本例删除后释放 3.3 GB。**注意**：删掉后就没有系统还原点了，因此前提是已经准备好镜像备份（见 [02](02-backup.md)）。

## 3.4 别动的东西

- `C:\Windows\Installer`（删了无法卸载/修复 MSI 软件）、`System32`、`DriverStore`（只能用 `pnputil` 清旧驱动包）。
- `Program Files` 下的运行库/WebView2（很多软件依赖）。
- `C:\Windows\WinSxS` 不能手删，只能 DISM。
- `ProgramData` 下驱动/显卡控制面板的数据（NVIDIA App、NGX 等）。
- 各种“系统优化大师”类的一键清理：容易误删，且常顺带关掉你不想要的服务。

## 3.5 清理后实测

| 阶段 | C 盘可用 |
|---|---|
| 初始 | 5.9 GB |
| 用户自行清一部分 | ~15.1 GB |
| 本流程清理工具缓存、旧安装包、Chrome 模型、DO 缓存、卷影副本等 | **29.9 GB** |

> 后续进入补丁阶段时空间还会因 LCU 展开而短时下降（见 [04](04-patch-level.md)），`Windows.old` 生成时会再占 20+ GB；因此**升级前的可用空间越多，后面越省心**。
