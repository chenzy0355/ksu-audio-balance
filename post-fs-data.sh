#!/system/bin/sh
# SELinux 上下文修复
MODDIR="${0%/*}"
chcon -R u:object_r:system_file:s0 "$MODDIR/system/bin" 2>/dev/null
chcon u:object_r:system_file:s0 "$MODDIR/audio-balance.sh" 2>/dev/null

# 修复: 某些 Windows 工具打包的 zip 反斜杠路径导致 webroot/system 目录缺失
# 检测到扁平文件时自动重建目录结构
if [ ! -d "$MODDIR/webroot" ] || [ ! -d "$MODDIR/system/bin" ]; then
  for f in "$MODDIR"/webroot* "$MODDIR"/system*; do
    [ -f "$f" ] || continue
    target="${f##*/}"       # 去掉目录前缀
    target="${target//\\//}" # 反斜杠替换为正斜杠
    destdir="$MODDIR/$(dirname "$target")"
    mkdir -p "$destdir"
    cp "$f" "$MODDIR/$target"
    rm -f "$f"
  done
fi
