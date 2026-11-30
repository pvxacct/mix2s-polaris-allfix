#!/system/bin/sh

chmod 0755 "$MODPATH/post-fs-data.sh" "$MODPATH/service.sh"
BT_LIB="$MODPATH/system/system_ext/lib64/libbluetooth_qti.so"

if [ -f "$BT_LIB" ]; then
    chown 0:0 "$BT_LIB"
    chmod 0644 "$BT_LIB"
    chcon u:object_r:system_lib_file:s0 "$BT_LIB" 2>/dev/null
fi
