# 02 · 备份（最低限度但够用）

升级前必须至少有三层保护中的前两层。这里记录的做法追求“少花时间、覆盖最致命的场景”。

| 优先级 | 备份内容 | 防什么 | 本次产物 |
|---|---|---|---|
| 必须 | **分区表原始备份** | MBR2GPT 转换异常、分区表损坏 | `disk0-MBR-first1MiB.bin`（1,048,576 字节）+ `disk-layout.txt` |
| 强烈建议 | **C 分区镜像** | 升级失败无法回滚、C 盘误操作、系统损坏 | `C-drive.pmf`（约 32 GB，DiskGenius 压缩镜像） |
| 建议 | 记录/配置导出 | 重装、迁移时快速恢复 | 激活信息、软件清单、浏览器书签、Git/SSH 配置、hosts 等 |
| 可选 | D/E 上不可再生文件 | 整盘故障 | 文档/项目自行归档到另一块盘或网盘 |

> 原地升级不会改动 D/E 分区，**其上的文档不需要为升级专门备份**；但若担心整盘级意外，把不可再生数据拷走一份即可。

## 2.1 分区表原始备份（1 MiB，几秒完成）

可直接运行 `scripts/00-backup-partition-table.ps1`（管理员），或手动执行：

```powershell
# 管理员 PowerShell
$dir = 'D:\pre-upgrade-backup'
New-Item -ItemType Directory -Path $dir -Force | Out-Null

# 读取物理磁盘前 1 MiB（包含 MBR 引导代码 + 分区表 + 磁盘签名）
$fs = [System.IO.File]::Open('\\.\PhysicalDrive0', 'Open', 'Read', 'ReadWrite')
$buf = New-Object byte[] 1048576
$read = $fs.Read($buf, 0, $buf.Length)
$fs.Close()
[System.IO.File]::WriteAllBytes("$dir\disk0-MBR-first1MiB.bin", $buf)

# 校验 + 确认 MBR 签名 55 AA（偏移 510）
Get-FileHash "$dir\disk0-MBR-first1MiB.bin" -Algorithm SHA256
"signature = {0:X2} {1:X2}" -f $buf[510], $buf[511]

# 同时导出分区布局（可选）
Get-Disk -Number 0 | Format-List Number, FriendlyName, PartitionStyle, Size, IsBoot, IsSystem |
  Out-File "$dir\disk-layout.txt"
Get-Partition -DiskNumber 0 | Format-Table PartitionNumber, DriveLetter, Offset, Size, IsActive, IsBoot, IsSystem, Type |
  Out-File "$dir\disk-layout.txt" -Append
```

**要点**：这份 1 MiB 是整个磁盘分区表的原件，一旦 MBR2GPT 出意外，可用 DiskGenius（工具 → 恢复分区表/搜索丢失分区）或 `dd` 类工具写回它来恢复 C/D/E 三个分区。建议再往 U 盘/手机/网盘存一份（文件只有 1 MB）。

## 2.2 C 分区镜像（约 30–60 分钟）

本机实测系统自带的 `wbadmin` **无法完成**（原因见下），最终用 DiskGenius 完成：

**步骤**
1. 磁盘管理里确认 C 分区大小（例如 100 GB，已用 64 GB）。
2. DiskGenius（单文件绿色版即可）→ 右键“以管理员身份运行”。
3. 左侧选中 **Disk 0 → C:（系统）分区** → 右键“备份分区到镜像文件”（或菜单 `Partition → Backup Partition to Image File...`）。
4. 路径保存到 `D:\pre-upgrade-backup\C-drive.pmf`，压缩选 **Fast/标准**，不设密码。
5. 备份类型 **Full Backup**，弹窗选 **Hot Backup（热备份）**（不重启、可在 Windows 内完成；再提示“无法锁定分区”选“是/继续”）。
6. 等待 10–30 分钟，完成后确认文件大小合理（本次 32 GB，压缩率约 50%）。

**还原方式**（写进 `RESTORE-README.txt`）：DiskGenius → 选中 C 分区 → “还原分区” → 选 `C-drive.pmf`。

### `wbadmin` 为什么失败（可跳过此坑）

尝试过的三种参数全部失败：

```cmd
wbadmin start backup -backupTarget:D: -include:C: -allCritical -quiet
wbadmin start backup -backupTarget:D: -allCritical -quiet
wbadmin start backup -backupTarget:D: -include:C: -quiet
```

- 前两种报 **“指定用于备份的其中一个卷无效，因为它不在固定驱动器上、不是 NTFS/ReFS 格式的卷或为只读卷”**，或 **“备份存储位置无效”**。
- 直接线索：诊断输出显示它把 100 GB 的 NTFS C 盘当成了 **`EFI System Partition`**（正常 ESP 应为约 100 MB FAT32）。这是 **MBR 磁盘 + 固件处于混合（UEFI/CSM）状态** 下 wbAdmin 的已知误判；同时页面文件位于 D 盘，`-allCritical` 会把 D 也列为源卷，而目标又是 D，于是又触发“存储位置无效”。
- 结论：**别在 wbAdmin 参数上折腾**，直接换 DiskGenius / 傲梅轻松备份。

## 2.3 记录导出（10 分钟，几十 KB）

```powershell
$out = 'D:\pre-upgrade-backup\records'; New-Item $out -ItemType Directory -Force | Out-Null

# 激活详情
cscript //nologo C:\Windows\System32\slmgr.vbs /dlv > "$out\activation.txt"

# 系统信息（含软件清单）
systeminfo > "$out\systeminfo.txt"
Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
                 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
                 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' |
  Where-Object DisplayName | Select-Object DisplayName, DisplayVersion |
  Sort-Object DisplayName -Unique | Out-String -Width 200 > "$out\installed-apps.txt"

# 浏览器书签（Chrome/Edge 的 Bookmarks 文件是 JSON，直接拷）
Copy-Item "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Bookmarks" "$out\chrome-bookmarks.json" -ErrorAction SilentlyContinue
Copy-Item "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Bookmarks" "$out\edge-bookmarks.json" -ErrorAction SilentlyContinue

# 开发/系统配置
Copy-Item "$env:USERPROFILE\.gitconfig" "$out\gitconfig" -ErrorAction SilentlyContinue
Copy-Item "$env:USERPROFILE\.ssh" "$out\ssh" -Recurse -ErrorAction SilentlyContinue
Copy-Item 'C:\Windows\System32\drivers\etc\hosts' "$out\hosts" -ErrorAction SilentlyContinue
```

注意：
- **不要**导出浏览器保存的密码为明文 CSV（安全隐患）；记着主账号密码重登即可。
- `hosts`、`.ssh`、KMS 主机地址等属于敏感配置，**不要提交到公开仓库**。
- 另建议：给 BIOS 当前关键设置拍几张照片（启动模式、Secure Boot、TPM/PTT、CSM），升级改 BIOS 后对照。

## 2.4 还原说明（写给自己）

把下面内容存为 `D:\pre-upgrade-backup\RESTORE-README.txt`：

```
1. disk0-MBR-first1MiB.bin —— 磁盘前 1MiB 原始备份（MBR 引导代码+分区表）
   用途：分区表损坏时恢复分区布局。
   方式：PE 下用 DiskGenius“恢复分区表”或把该文件写回 PhysicalDrive0 的 LBA0。
   注意：该备份是 MBR 时代的；若系统已转 GPT 并启用 UEFI，恢复它后还需把 BIOS 改回 CSM。

2. C-drive.pmf —— 升级前的 C 分区镜像（DiskGenius）
   用途：把系统盘还原到升级前状态（含全部已装软件与配置）。
   方式：DiskGenius → 选中 C 分区 → 还原分区 → 选该文件。
   注意：需 C 分区大小 >= 镜像原始大小；还原后视需要用原 MBR 布局启动。

3. records\ —— 激活、软件清单、书签、配置副本。
```
