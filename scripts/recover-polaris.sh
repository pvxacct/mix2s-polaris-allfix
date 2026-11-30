#!/system/bin/sh
#
# Re-enable polaris-allfix after it was accidentally disabled.
# This script does not delete the module and does not reboot automatically.

set -u

MOD=${MOD:-/data/adb/modules/polaris-allfix}
STAMP=$(date +%Y%m%d-%H%M%S)

if [ "$(id -u)" != "0" ]; then
    echo "ERROR: run this script as root (or from TWRP)."
    exit 1
fi

if [ ! -d /data/adb/modules ]; then
    echo "Mounting /data..."
    mount /data || {
        echo "ERROR: /data is not mounted."
        exit 1
    }
fi

if [ ! -d "$MOD" ]; then
    echo "ERROR: module directory not found: $MOD"
    echo "Install polaris-allfix-1.3.0.zip again, then run this script."
    exit 2
fi

echo "Recovering: $MOD"
for flag in disable remove skip_mount; do
    if [ -e "$MOD/$flag" ]; then
        backup="$MOD/$flag.recovered-$STAMP"
        mv "$MOD/$flag" "$backup" || exit 3
        echo "renamed: $flag -> $(basename "$backup")"
    else
        echo "not present: $flag"
    fi
done

MM=/data/adb/modules/magic_mount_rs
if [ -e "$MM/disable" ]; then
    echo
    echo "WARNING: Magic Mount-rs is disabled."
    echo "Enable it before rebooting, otherwise the Bluetooth library overlay will not load."
fi

sync
echo
echo "polaris-allfix is enabled again."
echo "Reboot manually. If the device still does not boot, use TWRP and check the module log."
