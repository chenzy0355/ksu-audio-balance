#!/system/bin/sh
# Audio Balance Auto-Switch — 用户交互工具
# 用法: audio-balance.sh <command> [args]

MODDIR="${0%/*}"
CONF="/data/adb/audio_balance.conf"
LOG="/data/adb/audio_balance.log"
DAEMON_PID_FILE="/data/adb/audio_balance_daemon.pid"

# ─────────────────────────────────────────────
# 工具函数
# ─────────────────────────────────────────────

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"
}

die() {
  echo "Error: $*" >&2
  exit 1
}

ensure_root() {
  [ "$(id -u)" = "0" ] || die "需要 Root 权限，请使用 su 执行"
}

ensure_conf() {
  if [ ! -f "$CONF" ]; then
    cat > "$CONF" << 'EOF'
# Audio Balance Auto-Switch 配置文件
# 格式: DEVICE_NAME|MAC_ADDRESS|HEADPHONE_BALANCE|SPEAKER_BALANCE
# 平衡值: -1.0(全左) ~ 1.0(全右), 0.0=居中
# HEADPHONE_BALANCE: 连接该设备时的 master_balance
# SPEAKER_BALANCE: 连接该设备时的 speaker_balance
# DEFAULT 行: 未匹配到任何设备时的默认值（必须存在）
#
# 示例:
# DEFAULT|0.0|0.0
# HUAWEI FreeClip 2|XX:XX:XX:XX:BC:B2|-0.28|0.11
# JBL Tour Pro 3|XX:XX:XX:XX:92:1F|0.0|0.11

DEFAULT|0.0|0.0
EOF
    echo "已创建默认配置: $CONF"
    echo "请运行 'audio-balance.sh setup' 配置设备"
  fi
}

# 获取当前活跃的蓝牙 A2DP 设备
# 输出: MAC地址|设备名  (如 "XX:XX:XX:XX:BC:B2|HUAWEI FreeClip 2")
# 无设备时输出空字符串
get_active_bt() {
  local line
  line=$(dumpsys bluetooth_manager 2>/dev/null | grep "Active:" | grep -v "NULL" | grep -v "Active: 0" | head -1)
  if [ -n "$line" ]; then
    local rest mac name
    rest=$(echo "$line" | sed 's/^[^:]*Active: *//')
    # MAC = 前6个冒号分隔字段
    mac=$(echo "$rest" | cut -d: -f1-6 | tr -d ' ')
    # 设备名 = 第7个冒号字段之后
    name=$(echo "$rest" | cut -d: -f7- | sed 's/^ *//')
    [ -n "$mac" ] && [ -n "$name" ] && echo "${mac}|${name}"
  fi
}

# 从配置文件中匹配设备
# 参数: $1 = 设备名
# 输出: 匹配行的 HEADPHONE_BALANCE|SPEAKER_BALANCE
match_device() {
  local dev_name="$1"
  local line
  # 先精确匹配设备名
  line=$(grep -i "|${dev_name}|" "$CONF" 2>/dev/null | head -1)
  if [ -z "$line" ]; then
    # 模糊匹配（设备名包含关系）
    while IFS= read -r l; do
      case "$l" in \#*|"") continue ;; esac
      local cfg_name
      cfg_name=$(echo "$l" | cut -d'|' -f1)
      if [ "$cfg_name" != "DEFAULT" ]; then
        case "$dev_name" in
          *${cfg_name}*|${cfg_name}*) line="$l"; break ;;
        esac
      fi
    done < "$CONF"
  fi
  if [ -n "$line" ]; then
    echo "$line" | cut -d'|' -f3-4
  fi
}

# 获取 DEFAULT 配置
get_default() {
  local line
  line=$(grep "^DEFAULT|" "$CONF" 2>/dev/null | head -1)
  if [ -n "$line" ]; then
    echo "$line" | cut -d'|' -f2-3
  else
    echo "0.0|0.0"
  fi
}

# 设置音量平衡
set_balance() {
  local headphone="$1"
  local speaker="$2"
  settings put system master_balance "$headphone"
  [ -n "$speaker" ] && settings put system speaker_balance "$speaker"
}

# 获取当前平衡值
get_balance() {
  local mb sb
  mb=$(settings get system master_balance 2>/dev/null)
  sb=$(settings get system speaker_balance 2>/dev/null)
  echo "${mb:-0}|${sb:-0}"
}

# ─────────────────────────────────────────────
# 子命令: show — 显示当前状态
# ─────────────────────────────────────────────
cmd_show() {
  echo "═══════════════════════════════════════"
  echo "  Audio Balance Auto-Switch — 状态"
  echo "═══════════════════════════════════════"
  echo ""

  # 当前平衡值
  local bal
  bal=$(get_balance)
  local mb=$(echo "$bal" | cut -d'|' -f1)
  local sb=$(echo "$bal" | cut -d'|' -f2)
  echo "  当前 master_balance  = $mb"
  echo "  当前 speaker_balance = $sb"
  echo ""

  # 当前蓝牙设备
  local bt
  bt=$(get_active_bt)
  if [ -n "$bt" ]; then
    local bt_mac=$(echo "$bt" | cut -d'|' -f1)
    local bt_name=$(echo "$bt" | cut -d'|' -f2)
    echo "  活跃蓝牙设备: $bt_name"
    echo "  MAC: $bt_mac"
    # 匹配配置
    local match
    match=$(match_device "$bt_name")
    if [ -n "$match" ]; then
      echo "  配置匹配: ✅ (耳机平衡=$(echo "$match" | cut -d'|' -f1), 扬声器平衡=$(echo "$match" | cut -d'|' -f2))"
    else
      echo "  配置匹配: ❌ 未找到该设备的配置"
    fi
  else
    echo "  活跃蓝牙设备: 无"
  fi
  echo ""

  # 默认配置
  local def
  def=$(get_default)
  echo "  默认平衡: 耳机=$(echo "$def" | cut -d'|' -f1), 扬声器=$(echo "$def" | cut -d'|' -f2)"

  # 守护进程状态
  if [ -f "$DAEMON_PID_FILE" ]; then
    local pid
    pid=$(cat "$DAEMON_PID_FILE")
    if kill -0 "$pid" 2>/dev/null; then
      echo "  守护进程: ✅ 运行中 (PID $pid)"
    else
      echo "  守护进程: ❌ 未运行 (PID 文件过期)"
    fi
  else
    echo "  守护进程: ❌ 未运行"
  fi

  echo ""
  echo "═══════════════════════════════════════"
}

# ─────────────────────────────────────────────
# 子命令: list — 列出配置的设备
# ─────────────────────────────────────────────
cmd_list() {
  echo "已配置的设备:"
  echo "──────────────────────────────────────────────────────"
  printf "  %-25s %-20s %-10s %-10s\n" "设备名" "MAC" "耳机平衡" "扬声器平衡"
  echo "──────────────────────────────────────────────────────"
  while IFS= read -r line; do
    case "$line" in \#*|"") continue ;; esac
    local name mac hp sp
    name=$(echo "$line" | cut -d'|' -f1)
    mac=$(echo "$line" | cut -d'|' -f2)
    hp=$(echo "$line" | cut -d'|' -f3)
    sp=$(echo "$line" | cut -d'|' -f4)
    printf "  %-25s %-20s %-10s %-10s\n" "$name" "$mac" "$hp" "$sp"
  done < "$CONF"
  echo "──────────────────────────────────────────────────────"
}

# ─────────────────────────────────────────────
# 子命令: set — 直接设置平衡值
# ─────────────────────────────────────────────
cmd_set() {
  local val="$1"
  [ -z "$val" ] && die "用法: audio-balance.sh set <value>  (范围 -1.0 ~ 1.0)"
  # 验证数值
  case "$val" in
    -[0-9]*|[0-9]*.*) ;;
    *) die "无效数值: $val (应为 -1.0 ~ 1.0)" ;;
  esac
  ensure_root
  set_balance "$val" ""
  echo "已设置 master_balance = $val"
  log "手动设置 master_balance=$val"
}

# ─────────────────────────────────────────────
# 子命令: add — 添加设备配置
# ─────────────────────────────────────────────
cmd_add() {
  local name="$1" mac="$2" balance="$3" speaker_bal="$4"
  [ -z "$name" ] && die "用法: audio-balance.sh add <设备名> <MAC> <耳机平衡> [扬声器平衡]"
  [ -z "$mac" ] && die "缺少 MAC 地址"
  [ -z "$balance" ] && die "缺少耳机平衡值"
  speaker_bal="${speaker_bal:-0.0}"
  ensure_conf

  # 检查是否已存在
  if grep -q "|${mac}|" "$CONF" 2>/dev/null; then
    # 更新
    local tmp="${CONF}.tmp"
    grep -v "|${mac}|" "$CONF" > "$tmp"
    echo "${name}|${mac}|${balance}|${speaker_bal}" >> "$tmp"
    mv "$tmp" "$CONF"
    echo "已更新: $name ($mac) → 耳机=$balance, 扬声器=$speaker_bal"
  else
    echo "${name}|${mac}|${balance}|${speaker_bal}" >> "$CONF"
    echo "已添加: $name ($mac) → 耳机=$balance, 扬声器=$speaker_bal"
  fi
  log "添加/更新设备: $name ($mac) balance=$balance speaker=$speaker_bal"

  # 通知守护进程重载配置
  if [ -f "$DAEMON_PID_FILE" ]; then
    local pid
    pid=$(cat "$DAEMON_PID_FILE")
    kill -USR1 "$pid" 2>/dev/null && echo "已通知守护进程重载配置"
  fi
}

# ─────────────────────────────────────────────
# 子命令: remove — 删除设备配置
# ─────────────────────────────────────────────
cmd_remove() {
  local name="$1"
  [ -z "$name" ] && die "用法: audio-balance.sh remove <设备名>"
  ensure_conf

  if grep -q "^${name}|" "$CONF" 2>/dev/null; then
    local tmp="${CONF}.tmp"
    grep -v "^${name}|" "$CONF" > "$tmp"
    mv "$tmp" "$CONF"
    echo "已删除: $name"
    log "删除设备: $name"
  else
    die "未找到设备: $name"
  fi
}

# ─────────────────────────────────────────────
# 子命令: auto — 自动检测并应用
# ─────────────────────────────────────────────
cmd_auto() {
  ensure_root
  ensure_conf

  local bt
  bt=$(get_active_bt)
  if [ -n "$bt" ]; then
    local bt_name
    bt_name=$(echo "$bt" | cut -d'|' -f2)
    local match
    match=$(match_device "$bt_name")
    if [ -n "$match" ]; then
      local hp sp
      hp=$(echo "$match" | cut -d'|' -f1)
      sp=$(echo "$match" | cut -d'|' -f2)
      set_balance "$hp" "$sp"
      echo "已匹配: $bt_name → 耳机=$hp, 扬声器=$sp"
      log "自动匹配: $bt_name → balance=$hp speaker=$sp"
      return
    fi
  fi
  # 无匹配，使用默认
  local def
  def=$(get_default)
  local hp sp
  hp=$(echo "$def" | cut -d'|' -f1)
  sp=$(echo "$def" | cut -d'|' -f2)
  set_balance "$hp" "$sp"
  echo "无匹配设备，使用默认: 耳机=$hp, 扬声器=$sp"
  log "使用默认: balance=$hp speaker=$sp"
}

# ─────────────────────────────────────────────
# 子命令: toggle — 在两个预设间切换
# ─────────────────────────────────────────────
cmd_toggle() {
  ensure_root
  local current
  current=$(settings get system master_balance 2>/dev/null)
  current="${current:-0}"

  # 找到非 DEFAULT 的第一个设备的平衡值作为"另一个"预设
  local alt
  alt=$(grep -v "^DEFAULT\|^#\|^$" "$CONF" 2>/dev/null | head -1 | cut -d'|' -f3)
  alt="${alt:-0.0}"

  local def
  def=$(get_default)
  local def_hp
  def_hp=$(echo "$def" | cut -d'|' -f1)

  # 如果当前接近默认值 → 切到设备值；否则切回默认
  local diff
  diff=$(echo "$current - $def_hp" | bc 2>/dev/null || echo "999")
  # 取绝对值
  case "$diff" in -*) diff=$(echo "0 - $diff" | bc 2>/dev/null || echo "999") ;; esac

  if [ "$(echo "$diff < 0.05" | bc 2>/dev/null || echo 0)" = "1" ]; then
    set_balance "$alt" ""
    echo "切换到: master_balance = $alt"
    log "toggle → $alt"
  else
    set_balance "$def_hp" ""
    echo "切换到: master_balance = $def_hp (默认)"
    log "toggle → $def_hp (默认)"
  fi
}

# ─────────────────────────────────────────────
# 子命令: setup — 交互式配置
# ─────────────────────────────────────────────
cmd_setup() {
  ensure_root
  ensure_conf

  echo "═══════════════════════════════════════"
  echo "  Audio Balance Auto-Switch — 设置向导"
  echo "═══════════════════════════════════════"
  echo ""

  # 设置默认值
  echo "── 步骤 1: 设置默认平衡值 ──"
  echo "（未匹配到设备时使用的值）"
  local cur_def
  cur_def=$(get_default)
  echo "当前默认: 耳机=$(echo "$cur_def" | cut -d'|' -f1), 扬声器=$(echo "$cur_def" | cut -d'|' -f2)"
  printf "输入新的默认耳机平衡值 (直接回车保持当前): "
  read -r new_def_hp
  printf "输入新的默认扬声器平衡值 (直接回车保持当前): "
  read -r new_def_sp
  new_def_hp="${new_def_hp:-$(echo "$cur_def" | cut -d'|' -f1)}"
  new_def_sp="${new_def_sp:-$(echo "$cur_def" | cut -d'|' -f2)}"

  # 更新 DEFAULT
  local tmp="${CONF}.tmp"
  grep -v "^DEFAULT\|^$" "$CONF" > "$tmp"
  echo "DEFAULT|${new_def_hp}|${new_def_sp}" > "$CONF"
  cat "$tmp" >> "$CONF"
  rm -f "$tmp"
  echo "默认值已设为: 耳机=$new_def_hp, 扬声器=$new_def_sp"
  echo ""

  # 添加设备
  echo "── 步骤 2: 配置蓝牙设备 ──"
  echo "（可为每个设备设置独立的平衡值）"
  echo ""

  # 列出已配对设备
  echo "扫描已配对的蓝牙设备..."
  local devices
  devices=$(dumpsys bluetooth_manager 2>/dev/null | grep -E "^\s+[0-9A-F]{2}:[0-9A-F]{2}:" | sed 's/.*\] //' | sort -u)
  if [ -n "$devices" ]; then
    echo "已配对设备:"
    local i=1
    while IFS= read -r dev; do
      echo "  $i) $dev"
      i=$((i + 1))
    done <<< "$devices"
  else
    echo "未找到已配对设备"
  fi
  echo ""

  while true; do
    printf "输入设备名 (或输入序号，直接回车跳过): "
    read -r dev_input

    [ -z "$dev_input" ] && break

    # 如果输入的是序号
    if echo "$dev_input" | grep -q "^[0-9]*$"; then
      dev_input=$(echo "$devices" | sed -n "${dev_input}p")
      [ -z "$dev_input" ] && { echo "无效序号"; continue; }
    fi

    local dev_name="$dev_input"
    printf "输入 MAC 地址 (如 XX:XX:XX:XX:BC:B2): "
    read -r dev_mac
    [ -z "$dev_mac" ] && { echo "MAC 不能为空"; continue; }

    printf "耳机平衡值 (如 -0.28 偏左, 0.0 居中, 0.15 偏右): "
    read -r dev_hp
    dev_hp="${dev_hp:-0.0}"

    printf "扬声器平衡值 (直接回车使用默认 $new_def_sp): "
    read -r dev_sp
    dev_sp="${dev_sp:-$new_def_sp}"

    cmd_add "$dev_name" "$dev_mac" "$dev_hp" "$dev_sp"
    echo ""
  done

  echo "═══════════════════════════════════════"
  echo "配置完成！"
  echo ""
  echo "当前配置:"
  cmd_list
  echo ""
  echo "使用方法:"
  echo "  audio-balance.sh auto      # 根据设备自动应用"
  echo "  audio-balance.sh toggle    # 手动切换"
  echo "  安装 KSU 模块后自动后台运行"
  echo "═══════════════════════════════════════"
}

# ─────────────────────────────────────────────
# 子命令: help
# ─────────────────────────────────────────────
cmd_help() {
  echo "Audio Balance Auto-Switch v1.0"
  echo ""
  echo "用法: audio-balance.sh <command> [args]"
  echo ""
  echo "命令:"
  echo "  setup                         交互式配置向导"
  echo "  show                          显示当前状态"
  echo "  list                          列出已配置设备"
  echo "  set <value>                   直接设置平衡值 (-1.0~1.0)"
  echo "  add <名称> <MAC> <平衡> [扬声器平衡]  添加/更新设备"
  echo "  remove <名称>                 删除设备配置"
  echo "  auto                          根据当前设备自动应用"
  echo "  toggle                        在默认和第一个设备间切换"
  echo "  daemon start|stop|status      管理守护进程"
  echo "  help                          显示此帮助"
  echo ""
  echo "配置文件: $CONF"
  echo "日志文件: $LOG"
}

# ─────────────────────────────────────────────
# 子命令: daemon — 管理守护进程
# ─────────────────────────────────────────────
cmd_daemon() {
  local action="$1"
  case "$action" in
    start)
      ensure_root
      if [ -f "$DAEMON_PID_FILE" ] && kill -0 "$(cat "$DAEMON_PID_FILE")" 2>/dev/null; then
        echo "守护进程已在运行 (PID $(cat "$DAEMON_PID_FILE"))"
        return
      fi
      # 守护进程会自己写 PID 文件
      setsid sh "$MODDIR/system/bin/audio-balance-daemon" </dev/null >/dev/null 2>&1 &
      sleep 1
      if [ -f "$DAEMON_PID_FILE" ]; then
        echo "守护进程已启动 (PID $(cat "$DAEMON_PID_FILE"))"
      else
        echo "守护进程已启动"
      fi
      ;;
    stop)
      if [ -f "$DAEMON_PID_FILE" ]; then
        local pid
        pid=$(cat "$DAEMON_PID_FILE")
        kill "$pid" 2>/dev/null
        rm -f "$DAEMON_PID_FILE"
        echo "守护进程已停止 (PID $pid)"
        log "守护进程停止 PID=$pid"
      else
        echo "守护进程未运行"
      fi
      ;;
    status)
      if [ -f "$DAEMON_PID_FILE" ] && kill -0 "$(cat "$DAEMON_PID_FILE")" 2>/dev/null; then
        echo "守护进程运行中 (PID $(cat "$DAEMON_PID_FILE"))"
      else
        echo "守护进程未运行"
      fi
      ;;
    *)
      die "用法: audio-balance.sh daemon start|stop|status"
      ;;
  esac
}

# ─────────────────────────────────────────────
# 主入口
# ─────────────────────────────────────────────
ensure_conf

case "${1:-help}" in
  show)     cmd_show ;;
  list)     cmd_list ;;
  set)      cmd_set "$2" ;;
  add)      cmd_add "$2" "$3" "$4" "$5" ;;
  remove)   cmd_remove "$2" ;;
  auto)     cmd_auto ;;
  toggle)   cmd_toggle ;;
  setup)    cmd_setup ;;
  daemon)   cmd_daemon "$2" ;;
  help|*)   cmd_help ;;
esac
