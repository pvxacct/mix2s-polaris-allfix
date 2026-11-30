# polaris-allfix 1.3.0

发布日期：2026-11-30

适用设备：Xiaomi MIX 2S（`polaris`）  
实测 ROM：HyperOS `OS1.0.2.0.TMNCNXM`（Android 13）  
Root 环境：BakaSU / KernelSU + Magic Mount-rs  
Magisk：不支持

## 下载

| 文件 | 用途 | 大小（字节） | SHA-256 |
| --- | --- | ---: | --- |
| `polaris-allfix-1.3.0.zip` | BakaSU/KernelSU 管理器安装的修复模块 | 3,240,844 | `eb74a521c8b7fc9bd325edf12fa2194055f95d94e3763ae0c1ee07286f31a81a` |
| `BakaSU-MIX2S-polaris-4.9.276-dev-gc4908462e86c-20261129.zip` | polaris AnyKernel3，TWRP/Recovery 刷入 | 14,871,821 | `95121361462ef192a7647ed9a38090e5233899cabd401cd06c09df3247933a4b` |
| `BakaSU-manager-v4.2.0-rc3-35289-arm64-v8a.apk` | BakaSU 管理器 APK | 10,375,568 | `6691fa4dd4725b5dc045a3a2cf064dedd10eaa51cdce355da2ce23912c7239d6` |

`SHA256SUMS.txt` 可用于批量校验下载文件。

## 模块内容

- 补齐 HyperOS 厂商 Modem/Wi-Fi 栈在 SELinux `Enforcing` 下所需的已测试规则。
- 修复 `libbluetooth_qti.so` 的 timer clock 与 scheduler 参数，消除 `timer_create_internal` / `sched_setscheduler` 导致的蓝牙进程崩溃。
- 修复 `/sys/class/leds/vibrator/*` 的 owner、mode 和 SELinux label。
- 在验证脚本中检查模块挂载、SELinux、Seccomp 和蓝牙库哈希。

## AK3 内核实测来源

AK3 内核段从当前设备已启动并验证的 boot 镜像提取：

```text
Linux localhost 4.9.276-dev-gc4908462e86c #2 SMP PREEMPT Sun Nov 29 18:32:25 CST 2026 aarch64 Toybox
```

设备断言为 `do.devicecheck=1`、`device.name1=polaris`、`IS_SLOT_DEVICE=0`，目标是 `/dev/block/bootdevice/by-name/boot`。AK3 不包含 boot.img 或 ramdisk，刷入时使用设备当前 ramdisk。

发布前已验证 ZIP CRC、可执行权限、内核 gzip 段、解压后的 `Image`、追加 DTB 和设备断言。最终 AK3 ZIP 未再次执行 TWRP 实刷；它是由当前实机已运行内核重建的发布包。

## 管理器来源

APK 从本次实测设备已安装的 `com.resukisu.resukisu` 原样拉取：

```text
label:       BakaSU
versionName: v4.2.0-rc3
versionCode: 35289
minSdk:      26
targetSdk:   37
ABI:         arm64-v8a
签名方案:    APK Signature Scheme v2
证书 DN:     CN=ReSukiSU, OU=N/A, O=ReSukiSU, L=Shantou, ST=Guangdong, C=CN
证书 SHA-256: d3469712b6214462764a1d8d3e5cbe1d6819a0b629791b9f4101867821f1df64
```

上游项目：<https://github.com/ReSukiSU/ReSukiSU>。此 APK 不是本仓库重新编译的产物。

## 实测结果

- 系统正常启动，`sys.boot_completed=1`。
- Wi-Fi 已连接，SELinux 保持 `Enforcing`。
- `com.android.bluetooth` 和 `system_server` 的 `Seccomp` 均为 `2`。
- 蓝牙栈启动正常，未复现原 timer/scheduler 崩溃。
- 模块库与 Magic Mount-rs 挂载后的 `/system_ext/lib64/libbluetooth_qti.so` 哈希一致。
- 振动器 sysfs 节点 owner/mode/label 正常。
- 未发现 Magisk 运行组件或 Magisk 模块残留。

未进行真实蓝牙耳机配对、通话、A2DP 长播和休眠唤醒矩阵测试。这里的结论是原崩溃路径已消除，不代表所有蓝牙场景均已验证。

## 安装与恢复

模块 ZIP 在 BakaSU/KernelSU 管理器中安装，不能直接由 TWRP 刷入。AK3 由 TWRP/Recovery 刷入，只适用于 polaris。

刷 AK3 前必须备份当前可启动的 BakaSU boot。刷入后无法开机时，恢复该 boot 备份，不要只刷原厂 boot。详细步骤见仓库 `README.md` 和 `docs/troubleshooting.md`。

不要关闭 `polaris-allfix` 或 `magic_mount_rs`。这套 HyperOS 环境已确认对两者存在启动依赖。

## 风险

本项目修改 SELinux 策略、厂商蓝牙库和启动分区，存在无法开机、数据丢失和保修失效风险。请先备份，并确认 ROM、内核、Magic Mount-rs 版本一致。其它 ROM 或其它 MIX 2S 内核版本不要直接套用。