#!/system/bin/sh
#
# Read-only diagnostics for MIX 2S (polaris) + polaris-allfix.
# Run as root on the booted ROM:
#   adb shell su -c "sh /data/adb/modules/polaris-allfix/validate-polaris.sh"

set +e

MOD=${MOD:-/data/adb/modules/polaris-allfix}
EXPECTED=7427858416d02420ad939eb16625368cedbfb4538abc0fc0674db8b0a8e1c4a6

section() { echo; echo "===== $* ====="; }

if [ "$(id -u)" != "0" ]; then
    echo "ERROR: run as root."
    exit 1
fi

section IDENTITY
id
echo "boot_completed=$(getprop sys.boot_completed)"
echo "device=$(getprop ro.product.device)"
echo "build=$(getprop ro.build.display.id)"
echo "android=$(getprop ro.build.version.release) (SDK $(getprop ro.build.version.sdk))"
echo "selinux=$(getenforce 2>/dev/null)"

section MODULE
cat "$MOD/module.prop" 2>&1
ls -ld "$MOD" "$MOD/system/system_ext/lib64" 2>&1
readlink -f "$MOD/system_ext" 2>&1
[ -e "$MOD/disable" ] && echo MODULE_DISABLED=1 || echo MODULE_DISABLED=0
[ -e "$MOD/remove" ] && echo MODULE_REMOVE=1 || echo MODULE_REMOVE=0
[ -e "$MOD/skip_mount" ] && echo MODULE_SKIP_MOUNT=1 || echo MODULE_SKIP_MOUNT=0

section MODULES_STATE
for d in /data/adb/modules/*; do
    [ -f "$d/module.prop" ] || continue
    name=$(grep '^id=' "$d/module.prop" | cut -d= -f2-)
    if [ -e "$d/disable" ]; then state=DISABLED; else state=ENABLED; fi
    [ -e "$d/remove" ] && state="$state,REMOVE"
    echo "$name=$state"
done
if [ -e /data/adb/modules/magic_mount_rs/disable ]; then
    echo "magic_mount_rs=DISABLED"
else
    echo "magic_mount_rs=ENABLED_OR_NOT_INSTALLED"
fi

section MAGIC_MOUNT_SCAN
grep -n -A14 -B3 'polaris-allfix' /data/adb/magic_mount/scan.ret 2>&1

section MOUNTED_LIBRARY
sha256sum /system_ext/lib64/libbluetooth_qti.so \
    "$MOD/system/system_ext/lib64/libbluetooth_qti.so" 2>&1
grep 'libbluetooth_qti.so' /proc/self/mountinfo 2>&1
grep 'polaris-allfix' /proc/self/mountinfo 2>&1

section BLUETOOTH_STATUS
cmd bluetooth_manager enable >/dev/null 2>&1
sleep 5
dumpsys bluetooth_manager 2>&1 | grep -E 'enabled:|state:|address:|crashed|restart' | head -n 40
BT_PID=$(pidof com.android.bluetooth | awk '{print $1}')
echo "BT_PID=$BT_PID"
if [ -n "$BT_PID" ]; then
    sha256sum "/proc/$BT_PID/root/system_ext/lib64/libbluetooth_qti.so" 2>&1
    grep -E '^(Name|Uid|Gid|Seccomp|Seccomp_filters):' "/proc/$BT_PID/status" 2>&1
    ps -o PID,NAME,LABEL -p "$BT_PID" 2>&1
    grep 'libbluetooth_qti.so' "/proc/$BT_PID/maps" 2>&1 | head -n 10
fi

section WIFI
cmd wifi status 2>&1
dumpsys connectivity 2>&1 | grep -E 'NetworkAgentInfo.*WIFI|VALIDATED|INTERNET' | head -n 20
ip -4 addr show wlan0 2>&1
ip route show table all 2>&1 | grep -E 'wlan0|default' | head -n 20
GW=$(ip route show table all 2>/dev/null | awk '/default/ {for (i=1; i<=NF; i++) if ($i=="via") {print $(i+1); exit}}')
if [ -n "$GW" ]; then
    echo "ping_gateway=$GW"
    ping -c 1 -W 2 "$GW" 2>&1 | tail -n 3
fi

section VIBRATOR
for node in state duration activate brightness; do
    ls -lZ "/sys/class/leds/vibrator/$node" 2>&1
done

section SECCOMP
for name in system_server com.android.bluetooth android.hardware.bluetooth@1.0-service-qti; do
    p=$(pidof "$name" | awk '{print $1}')
    echo "$name PID=$p"
    [ -n "$p" ] && grep -E '^(Name|Uid|Seccomp|Seccomp_filters):' "/proc/$p/status" 2>&1
done

section MAGISK_RESIDUE
for p in /data/adb/magisk /sbin/.magisk /debug_ramdisk/.magisk /data/adb/modules/*/magisk; do
    if [ -e "$p" ]; then ls -ld "$p"; else echo "absent: $p"; fi
done

section BOOTLOG_RELEVANT
logcat -d -b all -v brief 2>/dev/null \
    | grep -E 'FATAL:alarm.cc|timer_create_internal|sched_setscheduler.*EPERM|FATAL EXCEPTION.*bluetooth|Bluetooth.*(crash|fatal)' \
    | tail -n 60

section MODULE_LOG
cat /data/local/tmp/polaris-allfix.log 2>&1

section HASH_CHECK
local_hash=$(sha256sum "$MOD/system/system_ext/lib64/libbluetooth_qti.so" 2>/dev/null | awk '{print $1}')
[ "$local_hash" = "$EXPECTED" ] && echo LOCAL_V4_HASH_OK=1 || echo LOCAL_V4_HASH_OK=0
mounted_hash=$(sha256sum /system_ext/lib64/libbluetooth_qti.so 2>/dev/null | awk '{print $1}')
[ "$mounted_hash" = "$EXPECTED" ] && echo MOUNTED_V4_HASH_OK=1 || echo MOUNTED_V4_HASH_OK=0

echo
echo "Done."
