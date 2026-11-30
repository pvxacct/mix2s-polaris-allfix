#!/system/bin/sh

MODDIR=${0%/*}
LOG=/data/local/tmp/polaris-allfix.log
BASE=/sys/class/leds/vibrator
BT_SRC="$MODDIR/system/system_ext/lib64/libbluetooth_qti.so"

{
    echo "--- post-fs-data $(date) ---"

    if [ -f "$BT_SRC" ]; then
        /system/bin/chown root:root "$BT_SRC"
        /system/bin/chmod 0644 "$BT_SRC"
        /system/bin/chcon u:object_r:system_lib_file:s0 "$BT_SRC"
        echo "bluetooth source ready: $(sha256sum "$BT_SRC" 2>/dev/null)"
    else
        echo "bluetooth source missing: $BT_SRC"
    fi

    for node in state duration activate brightness; do
        path="$BASE/$node"
        if [ -e "$path" ]; then
            /system/bin/chown system:system "$path"
            /system/bin/chmod 0664 "$path"
            /system/bin/chcon u:object_r:sysfs_leds:s0 "$path"
        fi
    done
} >> "$LOG" 2>&1

exit 0
