# MIX 2S (polaris) All-Fix

面向小米 MIX 2S（`polaris`）的 KernelSU / BakaSU 系统级修复模块，把三项问题合并成一次系统化处理：

- HyperOS 厂商栈所需的 Modem / Wi-Fi SELinux 规则。
- 蓝牙 `libbluetooth_qti.so` 的 timer clock / scheduler 二进制修复。
- 振动器 sysfs 节点的 owner、mode 与 SELinux label 修复。

实测环境：HyperOS `OS1.0.2.0.TMNCNXM`（Android 13）、SELinux `Enforcing`、KernelSU/BakaSU + Magic Mount-rs。模块版本 `1.3.0`（`versionCode=4`）。

> **启动依赖警告**
>
> 在本文验证的 HyperOS 上，`polaris-allfix` 已被实测为启动依赖。关闭模块、创建 `disable` 文件或让模块目录进入卸载状态，可能导致无法开机。
>
> 不要为了“排除问题”直接关闭模块。需要恢复时运行仓库内的 `recover-polaris.sh`。同时不要关闭 `magic_mount_rs`，否则蓝牙库覆盖会失效，模块目录也可能不再按预期挂载。

## 发布文件

同一个 Release 提供三份文件，用途不同，不能互相替代：

| 文件 | 用途 | 大小（字节） | SHA-256 |
| --- | --- | ---: | --- |
| `polaris-allfix-1.3.0.zip` | 在 BakaSU/KernelSU 管理器中安装的修复模块 | 3,240,844 | `eb74a521c8b7fc9bd325edf12fa2194055f95d94e3763ae0c1ee07286f31a81a` |
| `BakaSU-MIX2S-polaris-4.9.276-dev-gc4908462e86c-20261129.zip` | 在 TWRP/Recovery 中刷入的 polaris AnyKernel3 | 14,871,821 | `95121361462ef192a7647ed9a38090e5233899cabd401cd06c09df3247933a4b` |
| `BakaSU-manager-v4.2.0-rc3-35289-arm64-v8a.apk` | BakaSU 管理器 APK | 10,375,568 | `6691fa4dd4725b5dc045a3a2cf064dedd10eaa51cdce355da2ce23912c7239d6` |

管理器 APK 是从本次实测设备已安装版本直接拉取的 `com.resukisu.resukisu`，不是本仓库重新编译的产物。包内标签为 `BakaSU`，`versionName=v4.2.0-rc3`，`versionCode=35289`，仅含 `arm64-v8a` 原生库。APK v2 签名证书：

```text
DN:       CN=ReSukiSU, OU=N/A, O=ReSukiSU, L=Shantou, ST=Guangdong, C=CN
SHA-256:  d3469712b6214462764a1d8d3e5cbe1d6819a0b629791b9f4101867821f1df64
```

上游管理器项目：<https://github.com/ReSukiSU/ReSukiSU>。本项目只发布为测试环境准备的 APK 副本；管理器的源码、签名和更新不由本仓库控制。

AK3 包只含 `Image.gz-dtb`、AnyKernel3 脚本和工具，不包含 `boot.img` 或 ramdisk。它的内核段来自本机当前正在运行并已通过 Wi-Fi、蓝牙、Seccomp 检查的 `4.9.276-dev-gc4908462e86c #2`（构建时间 `Sun Nov 29 18:32:25 CST 2026`）。内核 gzip 段的 SHA-256 为 `6f786838339b8823dc75e2d40a837a10c9243c4660cf5e9b87befe7c3458c35e`，解压后 `Image` 的 SHA-256 为 `75e65bafcca2b574b254d2720d38c24ca8afc34b6aa00e073056bc70779504b0`。

AK3 保留 `device.name1=polaris`、`do.devicecheck=1`、`BLOCK=/dev/block/bootdevice/by-name/boot` 和 `IS_SLOT_DEVICE=0`。发布前已校验 ZIP CRC、文件权限、内核段哈希和设备断言；最终 ZIP 本身没有再执行一次 TWRP 实刷。

## 修复内容

### 1. Wi-Fi / Modem SELinux

`module/sepolicy.rule` 补齐该 HyperOS 厂商栈在 Enforcing 下缺少的访问规则，覆盖 `rmt_storage`、radio、telephony、display、audio、location、vibrator 等服务的启动依赖。规则来自实机 `avc: denied` 排查和回归测试，属于**特定 ROM 的已测试集合**，不是通用策略。

### 2. 蓝牙库

模块把原厂库覆盖到：

```text
/system/system_ext/lib64/libbluetooth_qti.so
        -> /system_ext/lib64/libbluetooth_qti.so
```

补丁只修改原库的 10 个字节：

| 文件偏移 | 原指令语义 | 修复后 |
| --- | --- | --- |
| `0x5a7fd4` | 使用当前 timer clock | 固定为 clock `1` |
| `0x5a8024` | `SCHED_FIFO`、优先级字段非 0 | `SCHED_OTHER`、优先级 `0` |
| `0x5a8038` | 写入非 0 优先级 | 写入 `0` |

它针对以下崩溃路径：

```text
timer_create_internal ... clock 7 ... EPERM
pthread_create ... sched_setscheduler(1, {1}) ... EPERM
FATAL:alarm.cc(179)
```

### 3. 振动器 sysfs

`post-fs-data.sh` 和 `service.sh` 会把以下节点修复为 `system:system 0664`，并设置 `u:object_r:sysfs_leds:s0`：

```text
/sys/class/leds/vibrator/{state,duration,activate,brightness}
```

这就是常说的“vibrator sysfs fix”：不是改振动强度算法，而是修复 Android framework 能否按正确权限写入 HAL 暴露的 sysfs 节点。

## 实测状态

在测试设备上已完成以下检查：

- 系统正常启动，`sys.boot_completed=1`。
- Wi-Fi 已连接，网关/外网可达。
- SELinux 为 `Enforcing`。
- 蓝牙可开启，`com.android.bluetooth` 未出现原崩溃。
- `com.android.bluetooth` 与 `system_server` 均为 `Seccomp: 2`。
- 振动器节点 owner/mode/label 正常。
- 模块库与挂载后的 `/system_ext/lib64/libbluetooth_qti.so` 哈希一致。
- 未发现 Magisk 运行组件或模块残留。

厂商 Bluetooth HAL `android.hardware.bluetooth@1.0-service-qti` 的 `Seccomp: 0` 是此 ROM 的原厂状态，本模块没有修改它。

**未完成项：** 没有进行真实蓝牙耳机配对、通话、A2DP 长时间播放和休眠唤醒矩阵测试。当前结论是“蓝牙栈不再因该 timer/scheduler 问题崩溃”，不等于所有蓝牙场景已经验证完毕。

## 仓库不包含什么

Git 仓库的源码树不提交以下文件：

- 原厂或修改后的 `libbluetooth_qti.so`
- `boot.img`、ROM、OTA 包
- 已构建的模块 ZIP、AK3 ZIP 和管理器 APK
- 设备日志、截图和个人数据

发布用二进制只作为 Release 附件，不写入 Git 历史。原厂库的版权和分发条件仍归原厂所有。

自行构建时必须从自己的原厂固件中取得原库。这样可以避免在源码仓库中提交闭源厂商二进制，也避免不同 ROM 版本的库被误用。

原库必须同时满足：

```text
size:   6972024 bytes
SHA-256: 3ef6ba34b3e73b4b0d1304590ffd43712a7840e826bf7ab502a3af9c02a91b7c
```

生成库的固定哈希：

```text
SHA-256: 7427858416d02420ad939eb16625368cedbfb4538abc0fc0674db8b0a8e1c4a6
```

## 构建

要求 Python 3.9+，不需要第三方 Python 包。

1. 获取**未覆盖**的原库，放到 `input/libbluetooth_qti.so`。

   最可靠的方法是在 TWRP 中操作，因为正常开机的 Android 里 `/system_ext` 已经被模块覆盖：

   ```sh
   adb shell mount /data
   adb pull /system_ext/lib64/libbluetooth_qti.so input/libbluetooth_qti.so
   sha256sum input/libbluetooth_qti.so
   ```

   也可以从对应原厂固件的 `system_ext` 镜像中提取同一路径。不要从已启用本模块的 `/system_ext` 直接拉取。

2. 构建：

   ```sh
   python tools/patch_and_build.py --stock-lib input/libbluetooth_qti.so
   ```

   Windows PowerShell 同样适用：

   ```powershell
   python tools\patch_and_build.py --stock-lib input\libbluetooth_qti.so
   ```

3. 输出文件：

   ```text
   dist/polaris-allfix-1.3.0.zip
   ```

构建器会在任何写入前验证原库长度、整体 SHA-256 和每个补丁偏移处的原始字节；不匹配就直接退出。它还用固定时间戳生成可复现 ZIP，并检查 ZIP 根目录结构和文件列表。

## 安装

仅支持 KernelSU / BakaSU，不支持 Magisk。三份 Release 文件用途不同：模块 ZIP 由管理器安装，AK3 由 TWRP/Recovery 安装，管理器 APK 用 `adb` 或文件管理器安装。

### 模块 ZIP（BakaSU/KernelSU 管理器）

1. 确认 BakaSU/KernelSU 和 Magic Mount-rs 正常工作。
2. 在管理器中进入“模块” → “从本地安装”，选择 `polaris-allfix-1.3.0.zip`。
3. 安装完成后重启。
4. 重启后**不要关闭模块**，也**不要关闭 Magic Mount-rs**。

模块 ZIP 没有 `META-INF` 刷机包入口，不能由 TWRP 直接安装。TWRP 只用于恢复时执行脚本。

### AnyKernel3 ZIP（TWRP / Recovery）

该 AK3 只适用于 `polaris`，会改写 boot 分区。已经运行同一个 `4.9.276-dev-gc4908462e86c` 内核且状态正常时，不需要为了安装模块再次刷 AK3。

刷入前先备份**当前可启动的 BakaSU boot**。不要只备份原厂 boot，也不要事后只恢复原厂 boot，否则会同时丢掉 BakaSU 和本模块依赖的启动环境。

```sh
adb shell su -c "dd if=/dev/block/bootdevice/by-name/boot of=/sdcard/boot-polaris-before-ak3.img"
adb pull /sdcard/boot-polaris-before-ak3.img
sha256sum boot-polaris-before-ak3.img
```

然后在 TWRP/Recovery 中安装：

```text
BakaSU-MIX2S-polaris-4.9.276-dev-gc4908462e86c-20261129.zip
```

刷入完成后重启。不要使用 OnePlus、其它机型或来源不明的 AnyKernel3 包；本包内的 `do.devicecheck=1` 和 `device.name1=polaris` 会拒绝错误设备。

### 管理器 APK

```sh
adb install -r BakaSU-manager-v4.2.0-rc3-35289-arm64-v8a.apk
```

该 APK 是实测设备已安装版本的原样副本。若设备已经能正常使用 BakaSU，不需要覆盖安装。

## 验证

模块 ZIP 内附带 `validate-polaris.sh`，安装后位于：

```text
/data/adb/modules/polaris-allfix/validate-polaris.sh
```

执行：

```sh
adb shell su -c "sh /data/adb/modules/polaris-allfix/validate-polaris.sh"
```

重点检查：

```text
MODULE_DISABLED=0
LOCAL_V4_HASH_OK=1
MOUNTED_V4_HASH_OK=1
selinux=Enforcing
com.android.bluetooth ... Seccomp: 2
system_server ... Seccomp: 2
```

再检查模块日志：

```sh
adb shell su -c "cat /data/local/tmp/polaris-allfix.log"
```

## 无法开机 / 恢复

如果误关了模块，优先尝试用已开机的 ADB 恢复：

```sh
adb shell su -c "sh /data/adb/modules/polaris-allfix/recover-polaris.sh"
adb reboot
```

如果系统已经无法启动，在 TWRP + ADB 中执行：

```sh
adb shell mount /data
adb shell sh /data/adb/modules/polaris-allfix/recover-polaris.sh
adb reboot
```

脚本只会把 `disable`、`remove`、`skip_mount` 标记重命名为带时间戳的备份，然后 `sync`；不会删除模块，也不会自动重启。

如果 `magic_mount_rs` 也被禁用，需要在 TWRP 中恢复它的 `disable` 标记：

```sh
adb shell mount /data
adb shell "mv /data/adb/modules/magic_mount_rs/disable \
  /data/adb/modules/magic_mount_rs/disable.recovered-$(date +%Y%m%d-%H%M%S)"
adb reboot
```

### 刷 AK3 后无法开机

在 TWRP + ADB 中恢复刷 AK3 前备份的 boot，而不是直接恢复原厂 boot：

```sh
adb shell mount /data
adb push boot-polaris-before-ak3.img /tmp/boot-polaris-before-ak3.img
adb shell dd if=/tmp/boot-polaris-before-ak3.img of=/dev/block/bootdevice/by-name/boot
adb shell sync
adb reboot
```

若没有 boot 备份，先不要反复盲刷。应恢复完整的同版本 ROM/基线和 Magic Mount-rs 环境，再重新安装 manager 与模块；单独刷回原厂 boot 可能因为模块依赖和 SELinux 策略不一致继续无法启动。

## Magisk 说明

本项目不安装、不依赖、也不兼容 Magisk：

- `sepolicy.rule` 的加载语义按 KernelSU/BakaSU 验证。
- 蓝牙库依赖 Magic Mount-rs 在 Android 启动前完成覆盖。
- 测试机的模块扫描日志为 `/data/adb/magic_mount/scan.ret`。

检查 Magisk 残留：

```sh
for p in /data/adb/magisk /sbin/.magisk /debug_ramdisk/.magisk /data/adb/modules/*/magisk; do
  if [ -e "$p" ]; then ls -ld "$p"; else echo "absent: $p"; fi
done
```

## 已知限制与安全提示

- 只在上述 HyperOS 版本和对应原库上验证；LineageOS、crDroid 或其它 HyperOS 版本不要直接使用。
- 原库来自闭源厂商组件。源码仓库只提交偏移、字节、脚本和构建工具；Release 中的预构建模块包含补丁后的厂商二进制，仅用于复现本文实测环境。
- SELinux 规则是为该 ROM 的一组已知拒绝项放行，不代表完整安全审计。
- 修改蓝牙调度行为和 SELinux 策略会改变系统安全边界，请自行评估风险。
- OTA/系统更新前不要直接删除模块导致设备无法启动；应先在 TWRP 备份并准备恢复流程。
- 刷机有数据丢失、变砖和保修失效风险，请先备份。

技术细节见 [`docs/technical-notes.md`](docs/technical-notes.md)，故障排查见 [`docs/troubleshooting.md`](docs/troubleshooting.md)。
