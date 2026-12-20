# 05 · MBR → GPT 与固件（UEFI / Secure Boot）

Windows 11 要求系统盘为 **GPT + UEFI 启动 + TPM 2.0 + Secure Boot 能力**。很多老机器（本机）是 **MBR + Legacy 引导**，必须先转 GPT 再改 BIOS，两者缺一不可。

## 5.1 转换前置条件（逐条确认）

| 条件 | 检查方式 | 本例 |
|---|---|---|
| 磁盘不是 BitLocker 加密 | `manage-bde -status` | 无 BitLocker |
| 最多 3 个主分区（MBR 限制） | `Get-Partition -DiskNumber 0` | 3 个主分区：C(系统/活动/引导) + D + E |
| 磁盘尾部有足够空间放 GPT 头（约 16–33 KB，需 ≥1 MB） | 看最后分区的末尾与磁盘总容量差值 | 尾部约 0.3 MB 空闲（MBR2GPT 校验通过） |
| 分区为基本数据分区（无扩展/逻辑分区布局问题） | 同上 | 纯主分区，无逻辑分区 |
| **已有分区表备份 + C 分区镜像** | 见 [02](02-backup.md) | 1 MiB raw + `C-drive.pmf` |

> **关键警告**：MBR2GPT 不可逆。转换会压缩 C 分区尾部、创建新的 EFI 系统分区；出错的唯一兜底就是第 2 节的备份。转换前一定确认备份文件还在、大小正常。

## 5.2 校验与转换

建议用 `scripts/03-mbr2gpt.ps1`（先 validate，通过后再要你手输 `YES` 才 convert）。等价的手动命令（管理员 CMD / PowerShell）：

```cmd
:: 1) 只读校验，不改磁盘
mbr2gpt /validate /disk:0 /allowFullOS

:: 2) 校验通过后转换（不可逆；会提示确认）
mbr2gpt /convert /disk:0 /allowFullOS
```

本例实测输出（节选）：

```text
MBR2GPT: Attempting to validate disk 0
MBR2GPT: Retrieving layout of disk
MBR2GPT: Validating layout, disk sector size is: 512 bytes
MBR2GPT: Validation completed successfully          ← validate 通过

MBR2GPT: Attempting to convert disk 0
MBR2GPT: Trying to shrink the OS partition
MBR2GPT: Creating the EFI system partition
MBR2GPT: Installing the new boot files
MBR2GPT: Performing the layout conversion
MBR2GPT: Migrating default boot entry
MBR2GPT: Fixing drive letter mapping
MBR2GPT: Conversion completed successfully
MBR2GPT: Before the new system can boot properly you need to switch the firmware to boot to UEFI mode!
```

转换耗时 **44 秒**。转换后布局（`Get-Partition`）：

| 分区 | 大小 | 说明 |
|---|---|---|
| C: | 99.90 GB（原 100.00 GB，尾部切出 EFI） | 系统 + 引导；GptType 为基本数据 |
| EFI 系统分区 | 98 MB（无盘符） | `c12a7328-f81f-11d2-ba4b-00a0c93ec93b` |
| D: | 427.00 GB | 未变 |
| E: | 426.87 GB | 未变 |

> 注：`mbr2gpt` 只新建 EFI 系统分区，不会额外创建 MSR 分区；转换前有 3 个主分区，转换后为 C + EFI + D + E 共 4 个分区（EFI 占用 C 尾部切出的约 100 MB 空间）。

**注意**：如果转换成功但不改 BIOS 就重启，会进不了系统（旧的 MBR 引导方式已失效）——这是预期现象。转换完成后直接重启，开机按 **Del** 进 BIOS。

## 5.3 BIOS 设置（以 AMI BIOS 为例）

| 项目 | 改为 | 找不到时怎么办 |
|---|---|---|
| CSM Support（兼容模块） | **Disabled** | 有些主板名 `Legacy Support` / `Launch CSM` |
| Boot Mode | **UEFI Only**（不要 UEFI+Legacy 双模） | 部分主板关闭 CSM 即自动纯 UEFI |
| Secure Boot | **Enabled** | 选项灰着/改不动 → 进 `Key Management` → **Restore Factory Keys / Install Default Secure Boot Keys** → 回来再开 |
| TPM / Intel PTT | **Enabled** | 本例原本已开（设备管理器里能看到“受信任的平台模块 2.0”） |
| Boot Option | **Windows Boot Manager** 在首位 | 保存后应该能看到 UEFI 硬盘项 |
| 保存 | `F10` → Yes | — |

### 进 Windows 后验证

```powershell
# 方式一：图形工具
msinfo32      # 看「BIOS 模式 = UEFI」「安全启动状态 = 已启用」
tpm.msc       # 看「TPM 已就绪」「规范版本 2.0」

# 方式二：命令行（可写进验收脚本）
(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -Name UEFISecureBootEnabled).UEFISecureBootEnabled   # 期望 1
(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name PEFirmwareType).PEFirmwareType                               # 2 = UEFI
Get-Disk -Number 0 | Select-Object PartitionStyle   # GPT
Get-CimInstance -Namespace root\cimv2\security\microsofttpm -ClassName Win32_Tpm | Select-Object IsEnabled_InitialValue, SpecVersion
```

同时打开“此电脑”确认 C、D、E 三个盘都能访问——盘符和文件最好在升级前就确认正常。

## 5.4 进不了系统 / 找不到选项怎么办

- **黑屏或直接回到 BIOS**：重新进 BIOS 检查 CSM 是否真的关闭、Boot 顺序里有没有 `Windows Boot Manager`。先保证能 UEFI 启动进 Windows，再回头补 Secure Boot（但升级前 Secure Boot 必须开启）。
- **改 Secure Boot 后被要求重启进“Setup Mode”**：按提示进 Key Management 执行 Restore Factory Keys，再回 Secure Boot 页应为 Enabled。
- **千万别做**：格式化/删除分区/清盘/修复引导的“一键工具”；此时 D/E 里还有你的全部数据。真出问题用第 2 节的 1 MiB 备份 + 镜像兜底。
