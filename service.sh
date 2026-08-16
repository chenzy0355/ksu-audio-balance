#!/system/bin/sh
# KSU Module Service — 开机启动 Audio Balance 守护进程

MODDIR="${0%/*}"
CONF="/data/adb/audio_balance.conf"
DAEMON_PID_FILE="/data/adb/audio_balance_daemon.pid"

# 等待开机完成
until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 2; done
sleep 5

# 确保配置文件存在
if [ ! -f "$CONF" ]; then
  cat > "$CONF" << 'EOF'
# Audio Balance Auto-Switch 配置文件
# 格式: DEVICE_NAME|MAC_ADDRESS|HEADPHONE_BALANCE|SPEAKER_BALANCE
# 平衡值: -1.0(全左) ~ 1.0(全右), 0.0=居中
DEFAULT|0.0|0.0
EOF
fi

# 设置执行权限
chmod 755 "$MODDIR/audio-balance.sh"
chmod 755 "$MODDIR/system/bin/audio-balance-daemon"

# 启动守护进程
if [ ! -f "$DAEMON_PID_FILE" ] || ! kill -0 "$(cat "$DAEMON_PID_FILE")" 2>/dev/null; then
  nohup "$MODDIR/system/bin/audio-balance-daemon" > /dev/null 2>&1 &
  echo $! > "$DAEMON_PID_FILE"
fi
