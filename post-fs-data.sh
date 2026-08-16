#!/system/bin/sh
# SELinux 上下文修复
MODDIR="${0%/*}"
chcon -R u:object_r:system_file:s0 "$MODDIR/system/bin" 2>/dev/null
chcon u:object_r:system_file:s0 "$MODDIR/audio-balance.sh" 2>/dev/null
