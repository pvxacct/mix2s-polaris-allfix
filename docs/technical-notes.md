# 技术说明

## 1. 测试基线

| 项目 | 值 |
| --- | --- |
| 设备 | Xiaomi MIX 2S (`polaris`) |
| ROM | HyperOS `OS1.0.2.0.TMNCNXM` |
| Android | 13 |
| SELinux | Enforcing |
| Root | KernelSU / BakaSU |
| Overlay | Magic Mount-rs |
| 模块 | `polaris-allfix` 1.3.0 / `versionCode=4` |

本方案不使用 Magisk，不使用 `LD_PRELOAD` 包装器，也不直接修改只读分区。

## 2. 蓝牙库补丁

原库：

```text
path:    system_ext/lib64/libbluetooth_qti.so
size:    6972024
sha256:  3ef6ba34b3e73b4b0d1304590ffd43712a7840e826bf7ab502a3af9c02a91b7c
```

补丁库：

```text
sha256:  7427858416d02420ad939eb16625368cedbfb4538abc0fc0674db8b0a8e1c4a6
```

### 2.1 实际字节差异

```text
005A7FD4: F3 -> 33
005A7FD5: 03 -> 00
005A7FD6: 00 -> 80
005A7FD7: 2A -> 52
005A8024: 21 -> FF
005A8025: 00 -> 13
005A8026: 80 -> 00
005A8027: 52 -> B9
005A8028: 37 -> 01
005A8038: F7 -> FF
```

共 10 字节，文件长度不变。

### 2.2 反汇编含义

`0x5a7fd4`：

```text
before: mov w19, w0
after:  mov w19, #1
```

该值用于 timer clock 路径。HyperOS 原厂组合会把不支持的 clock `7` 传进 timer 创建流程；补丁固定为 clock `1`。

`0x5a8024`：

```text
before: mov w1, #1
        mov w23, #1
after:  str wzr, [sp, #0x10]
        mov w1, #0
```

原始代码把 pthread scheduler policy 设为 `SCHED_FIFO`（1）。在受限的 Android 蓝牙进程里，后续 `sched_setscheduler` 返回 `EPERM`。补丁改成 `SCHED_OTHER`（0）。

`0x5a8038`：

```text
before: str w23, [sp, #8]
after:  str wzr, [sp, #8]
```

把传入调度参数结构体的 `sched_priority` 从 1 改为 0，与 `SCHED_OTHER` 匹配。

这是一个针对特定厂商编译产物的定点补丁，不是通用 ABI hook。换 ROM、换库或换编译器版本都必须重新分析，构建器会拒绝哈希不匹配的文件。

### 2.3 为什么用模块覆盖

模块路径：

```text
/data/adb/modules/polaris-allfix/system/system_ext/lib64/libbluetooth_qti.so
```

Magic Mount-rs 在启动早期把模块目录覆盖到：

```text
/system_ext/lib64/libbluetooth_qti.so
```

因此：

- 真正的分区文件不被改写，卸载模块即可恢复系统文件。
- Bluetooth 进程启动时直接加载补丁库。
- 不依赖 JNI、Zygisk 或进程注入。
- `com.android.bluetooth` 以 system UID `1002` 运行；测试环境中该覆盖对它可见，无需修改 App Profile 或 KernelSU allowlist。

Magisk 不支持本组合；不要把本文的路径、SELinux 规则和挂载行为直接套到 Magisk。

## 3. SELinux 规则

`module/sepolicy.rule` 是一组已测试的 `allow` 规则。主要涉及：

- `rmt_storage` 访问 `ssr_device` 与 sysfs。
- radio/telephony 相关 HAL 的 `hwservice_manager` 和 `service_manager` 查找。
- display、allocator、surfaceflinger 等启动期服务查找。
- location、perf、MCD、vold、vibrator 等服务查找。

这些规则是在 HyperOS 上逐项排掉启动和功能异常后保留的集合。它们不是“通用 MIX 2S 修复包”，也没有经过最小权限安全审计。

查看 Enforcing 状态和拒绝：

```sh
getenforce
adb shell su -c "dmesg | grep 'avc: denied'"
adb shell su -c "logcat -d -b all | grep 'avc: denied'"
```

## 4. 振动器 sysfs 修复

Android framework 通过以下节点控制振动器：

```text
/sys/class/leds/vibrator/state
/sys/class/leds/vibrator/duration
/sys/class/leds/vibrator/activate
/sys/class/leds/vibrator/brightness
```

需要同时满足：

```text
owner: system:system
mode:  0664
label: u:object_r:sysfs_leds:s0
```

模块在 `post-fs-data` 阶段先修一次，在 `service` 阶段等待 `sys.boot_completed=1` 和节点出现后再修一次，避免早期节点尚未创建或 HAL 初始化时被重置。

这个修复只改变节点访问属性，不改变振动强度、波形或内核驱动逻辑。

## 5. Seccomp 现状

本模块不修改 seccomp 策略。测试结果：

| 进程 | Seccomp |
| --- | --- |
| `system_server` | 2 |
| `com.android.bluetooth` | 2 |
| `android.hardware.bluetooth@1.0-service-qti` | 0 |

前两者是 Android framework 进程，处于 seccomp filter 模式 2。QTI Bluetooth HAL 的 0 是该厂商 ROM 的原厂配置；没有可靠证据表明修改它会改善本问题，因此保持原状。

## 6. 已验证状态

在测试机上观测到：

```text
sys.boot_completed=1
getenforce=Enforcing
Wi-Fi connected + gateway reachable
Bluetooth ON
Bluetooth fatal/timer EPERM logs absent after boot
LOCAL_V4_HASH_OK=1
MOUNTED_V4_HASH_OK=1
vibrator nodes present with expected attributes
no Magisk runtime/module residue found
```

未验证：

- 蓝牙耳机配对与重连矩阵。
- HFP 通话、A2DP 长时播放、AVRCP 控制。
- 深度休眠/唤醒后的蓝牙恢复。
- 不同 Wi-Fi 加密方式、热点、漫游场景。

因此不应把当前结果表述为“蓝牙/Wi-Fi 全部场景已完成认证测试”。

## 7. 恢复设计

模块被意外禁用后，`recover-polaris.sh` 只做可逆操作：

1. 确认 root 和 `/data` 已挂载。
2. 将 `disable`、`remove`、`skip_mount` 重命名为带时间戳的备份。
3. `sync` 并提示手动重启。

脚本不删除模块、不改分区、不自动重启，避免在未知启动故障上继续扩大变量。
