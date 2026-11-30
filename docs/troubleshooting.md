# 故障排查

## 先确认不要做什么

- 不要关闭 `polaris-allfix`。此 HyperOS 上它已经是启动依赖。
- 不要关闭 `magic_mount_rs`。否则 `/system_ext/lib64/libbluetooth_qti.so` 不会被覆盖。
- 不要删除真实的 `/system_ext/lib64/libbluetooth_qti.so`。
- 不要把从已开机系统拉出的 `/system_ext/lib64/libbluetooth_qti.so` 当作“原库”；它可能已经是被本模块覆盖后的补丁库。

## 无法开机

### 情况 A：还能进入 ADB

```sh
adb shell su -c "sh /data/adb/modules/polaris-allfix/recover-polaris.sh"
adb reboot
```

### 情况 B：只能进入 TWRP

```sh
adb shell mount /data
adb shell sh /data/adb/modules/polaris-allfix/recover-polaris.sh
adb reboot
```

脚本会把禁用标记重命名而不是删除。恢复后检查：

```sh
adb shell su -c "ls -la /data/adb/modules/polaris-allfix"
adb shell su -c "cat /data/adb/modules/polaris-allfix/module.prop"
```

如果 `recover-polaris.sh` 不存在，说明模块目录已被删除或 ZIP 尚未安装；重新在 KernelSU/BakaSU 中安装模块，再进入 TWRP 恢复。

### 情况 C：Magic Mount-rs 也被禁用

```sh
adb shell mount /data
adb shell "mv /data/adb/modules/magic_mount_rs/disable \
  /data/adb/modules/magic_mount_rs/disable.recovered-$(date +%Y%m%d-%H%M%S)"
adb reboot
```

不要在没有备份和恢复路径时继续叠加修改启动分区。

## 模块安装后没有生效

检查：

```sh
adb shell su -c "cat /data/adb/modules/polaris-allfix/module.prop"
adb shell su -c "ls -la /data/adb/modules/polaris-allfix"
adb shell su -c "grep -n -A14 -B3 polaris-allfix /data/adb/magic_mount/scan.ret"
adb shell su -c "grep polaris-allfix /proc/self/mountinfo"
```

确认：

- KernelSU/BakaSU 模块页显示已启用。
- Magic Mount-rs 处于启用状态。
- `/data/adb/modules/polaris-allfix/disable` 不存在。
- `/data/adb/modules/polaris-allfix/skip_mount` 不存在。

## 蓝牙仍崩溃

先确认实际挂载的库哈希：

```sh
adb shell su -c "sha256sum /system_ext/lib64/libbluetooth_qti.so"
adb shell su -c "sha256sum /data/adb/modules/polaris-allfix/system/system_ext/lib64/libbluetooth_qti.so"
```

两者都应为：

```text
7427858416d02420ad939eb16625368cedbfb4538abc0fc0674db8b0a8e1c4a6
```

如果不是，模块覆盖没有生效。不要用 `LD_PRELOAD` 或手工 bind mount 绕过去；先修复 Magic Mount-rs。

再收集：

```sh
adb shell su -c "dumpsys bluetooth_manager | grep -E 'enabled:|state:|crashed|restart'"
adb shell su -c "logcat -d -b all | grep -E 'timer_create_internal|sched_setscheduler|FATAL:alarm.cc|FATAL EXCEPTION.*bluetooth'"
adb shell su -c "cat /data/local/tmp/polaris-allfix.log"
```

## Wi-Fi 仍不可用

```sh
adb shell su -c "cmd wifi status"
adb shell su -c "dumpsys connectivity | grep -E 'WIFI|VALIDATED|INTERNET'"
adb shell su -c "ip -4 addr show wlan0"
adb shell su -c "ip route show table all"
adb shell su -c "dmesg | grep -E 'avc: denied|wlan|rmt_storage' | tail -n 100"
```

如果 `getenforce` 不是 `Enforcing`，先恢复 Enforcing 再复测；宽松模式会掩盖策略问题，不能证明修复有效。

## 振动器无反应

```sh
adb shell su -c "ls -lZ /sys/class/leds/vibrator/"
adb shell su -c "for n in state duration activate brightness; do ls -lZ /sys/class/leds/vibrator/$n; done"
```

预期 owner 为 `system system`，mode 为 `0664`，context 为 `u:object_r:sysfs_leds:s0`。如果节点不存在，是内核/HAL 层问题，不是本模块脚本能解决的。

## 检查 Magisk 残留

```sh
adb shell su -c 'for p in /data/adb/magisk /sbin/.magisk /debug_ramdisk/.magisk /data/adb/modules/*/magisk; do if [ -e "$p" ]; then ls -ld "$p"; else echo "absent: $p"; fi; done'
```

本项目不负责卸载 Magisk。如果还有 Magisk 模块或运行组件，先明确其与本项目是否冲突；不要把 Magisk 的修复方式直接套到 KernelSU/BakaSU。

## 构建失败

`tools/patch_and_build.py` 报以下错误是预期保护：

- `unexpected source size`：文件不是测试长度。
- `unexpected source SHA-256`：不是测试基线原库。
- `source bytes differ at ...`：补丁偏移已经被改过或版本不对。
- `patched SHA-256 ... does not match`：构建脚本被修改或补丁不完整。
- `staging is missing required entries`：模块目录缺少文件。

不要绕过校验。换 ROM 后应重新做二进制分析，而不是把 `PATCHES` 强行套到新库。

## 提交问题前准备

请提供：

- ROM 完整版本号、Android 版本、SELinux 状态。
- KernelSU/BakaSU 与 Magic Mount-rs 版本。
- `validate-polaris.sh` 的完整输出。
- 原库与生成库的 SHA-256。
- 相关 `logcat`、`dmesg` 和 `/data/local/tmp/polaris-allfix.log`。

请先删除个人信息、Wi-Fi 名称/MAC、蓝牙地址和账号信息。
