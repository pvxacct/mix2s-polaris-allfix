#!/system/bin/sh

MODDIR=${0%/*}
LOG=/data/local/tmp/polaris-allfix.log
BASE=/sys/class/leds/vibrator
BT_SRC="$MODDIR/system/system_ext/lib64/libbluetooth_qti.so"
BT_DST=/system_ext/lib64/libbluetooth_qti.so
i=0

while [ "$i" -lt 150 ] && [ "$(getprop sys.boot_completed)" != "1" ]; do
    sleep 1
    i=$((i + 1))
done

i=0
while [ "$i" -lt 100 ]; do
    if [ -e "$BASE/state" ] && [ -e "$BASE/duration" ] && [ -e "$BASE/activate" ] && [ -e "$BASE/brightness" ]; then
        break
    fi
    sleep 0.2
    i=$((i + 1))
done

{
    echo "--- service $(date) ---"
    for node in state duration activate brightness; do
        path="$BASE/$node"
        if [ -e "$path" ]; then
            /system/bin/chown system:system "$path" || echo "chown failed: $node"
            /system/bin/chmod 0664 "$path" || echo "chmod failed: $node"
            /system/bin/chcon u:object_r:sysfs_leds:s0 "$path" || echo "chcon failed: $node"
        else
            echo "missing: $path"
        fi
    done
    /system/bin/ls -lZ "$BASE/state" "$BASE/duration" "$BASE/activate" "$BASE/brightness"

    echo "bluetooth source: $(sha256sum "$BT_SRC" 2>/dev/null)"
    echo "bluetooth mounted: $(sha256sum "$BT_DST" 2>/dev/null)"
    echo "selinux: $(getenforce 2>/dev/null)"
} >> "$LOG" 2>&1

exit 0
