# Audio Balance Auto-Switch

> 根据蓝牙耳机自动切换 Android 左右音量平衡的 KernelSU / Magisk 模块

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Android](https://img.shields.io/badge/Android-10%2B-green.svg)]()
[![Magisk](https://img.shields.io/badge/Magisk-20.4%2B-orange.svg)]()
[![KernelSU](https://img.shields.io/badge/KernelSU-Supported-purple.svg)]()

## 功能

- 🎧 **自动切换** — 检测到指定蓝牙耳机连接时，自动调整左右音量平衡
- 🎛️ **WebUI 配置** — 图形化界面，支持 KSU Manager 原生 WebUI 和 [ksuwebui](https://github.com/a13e300/ksuwebui) App
- ⚙️ **CLI 工具** — 完整命令行支持，适合脚本自动化
- 📱 **多设备支持** — 每个蓝牙设备独立配置平衡值
- 🔄 **后台守护** — 开机自启，省电优化的实时监听

## 安装

### Magisk

1. 下载 `audio-balance-magisk-v1.0.zip`
2. Magisk Manager → 模块 → 从本地安装
3. 选择下载的 zip 文件
4. 重启手机
5. 安装 [ksuwebui](https://github.com/a13e300/ksuwebui) App 打开 WebUI 配置界面

### KernelSU

1. 下载 `ksu-audio-balance-v1.0.zip`
2. KSU Manager → 模块 → 从本地安装
3. 重启手机
4. KSU Manager → Audio Balance Auto-Switch → 打开 WebUI

## 快速开始

### 方式一：WebUI（推荐）

安装后在 ksuwebui 或 KSU Manager 中打开模块的 WebUI 界面：

- 查看当前蓝牙连接状态和平衡值
- 拖动滑块调节左右平衡
- 一键保存到当前设备
- 管理已配置设备列表
- 控制守护进程

### 方式二：命令行

```bash
# 交互式配置向导
su -c "sh /data/adb/modules/ksu_audio_balance/audio-balance.sh setup"

# 直接设置平衡值 (-1.0 全左 ~ 1.0 全右)
su -c "sh /data/adb/modules/ksu_audio_balance/audio-balance.sh set -0.28"

# 查看当前状态
su -c "sh /data/adb/modules/ksu_audio_balance/audio-balance.sh show"

# 根据当前连接设备自动应用
su -c "sh /data/adb/modules/ksu_audio_balance/audio-balance.sh auto"
```

## 配置文件

路径：`/data/adb/audio_balance.conf`

```
# 格式: 设备名|MAC地址|耳机平衡值|扬声器平衡值
# 平衡值: -1.0(全左) ~ 1.0(全右), 0.0=居中

POLL_INTERVAL=5
DEFAULT|0.0|0.0
HUAWEI FreeClip 2|XX:XX:XX:XX:BC:B2|-0.28|0.0
JBL Tour Pro 3|XX:XX:XX:XX:92:1F|0.0|0.0
```

| 字段 | 说明 |
|---|---|
| 设备名 | 匹配蓝牙设备名（支持模糊匹配） |
| MAC地址 | 精确匹配蓝牙 MAC 地址 |
| 耳机平衡 | 连接该设备时的 `master_balance` 值 |
| 扬声器平衡 | 连接该设备时的 `speaker_balance` 值 |

## CLI 命令参考

```
audio-balance.sh <command> [args]

命令:
  setup                         交互式配置向导
  show                          显示当前状态
  list                          列出已配置设备
  set <value>                   直接设置平衡值 (-1.0~1.0)
  add <名称> <MAC> <平衡> [扬声器]  添加/更新设备
  remove <名称>                 删除设备配置
  auto                          根据当前设备自动应用
  toggle                        在默认和第一个设备间切换
  daemon start|stop|status      管理守护进程
```

## 项目结构

```
ksu-audio-balance/
├── module.prop                      # 模块元信息
├── service.sh                       # 开机启动脚本
├── post-fs-data.sh                  # SELinux 上下文修复
├── audio-balance.sh                 # CLI 交互工具
├── config.example                   # 配置文件模板
├── system/
│   └── bin/
│       └── audio-balance-daemon     # 后台守护进程
└── webroot/
    ├── index.html                   # WebUI 主界面
    └── debug.html                   # API 调试工具
```

## 工作原理

Android 的左右音量平衡存储在 `Settings.System` 中：

```bash
# 耳机/蓝牙平衡
settings get system master_balance   # -1.0 ~ 1.0

# 扬声器平衡
settings get system speaker_balance  # -1.0 ~ 1.0
```

守护进程通过 `dumpsys audio` 快速检测蓝牙连接状态（~0.03s），仅在连接时调用 `dumpsys bluetooth_manager` 获取设备信息（~0.4s），匹配配置后自动写入对应的平衡值。

### 省电优化

- 蓝牙未连接时仅做轻量级 `dumpsys audio` 检测
- 设备名缓存：蓝牙持续连接时不重复查询
- 仅在设备切换时写入设置，避免频繁 I/O
- 支持 `SIGUSR1` 热重载配置，`SIGTERM` 优雅退出
- 日志自动轮转（超过 500 行截断至 300 行）

## 兼容性

| 项目 | 要求 |
|---|---|
| Android | 10+ (API 29+) |
| Root 方案 | Magisk 20.4+ 或 KernelSU |
| WebUI | KSU Manager 原生 / ksuwebui App |
| 已测试 | Samsung Galaxy Z Fold6 (One UI 6.x), Galaxy Tab S10 Ultra (Android 16) |

## License

MIT
