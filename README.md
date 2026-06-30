# BlackArch Tier 3 VM Installer

零接触安装脚本：在 Arch Linux 官方 Live ISO 里跑一行命令，自动把当前虚拟机磁盘装成 BlackArch base 系统（含 NetworkManager / sshd / sudo / BlackArch repo + keyring）。

不装任何桌面环境（headless 设计），用于做 Tier 3 VM —— 跑无线 / 蓝牙 / SDR 等需要 USB passthrough 的硬件场景。

## 用法

进入 Arch Live ISO 后：

```bash
# 1. 起网
sudo ip link set enp1s0 up
sudo dhcpcd enp1s0

# 2. 拉脚本并执行
curl -fsSL https://raw.githubusercontent.com/hua-6542/blackarch-tier3-installer/main/install-tier3-vm.sh -o install.sh
sudo bash install.sh
```

## 环境变量

| 变量 | 默认值 | 说明 |
|---|---|---|
| `TARGET_DISK` | `/dev/vda` | 目标盘 |
| `HOSTNAME` | `ba-tier3` | 主机名 |
| `USERNAME` | `karen` | 登录用户 |
| `TIMEZONE` | `Asia/Shanghai` | 时区 |
| `SKIP_CONFIRM` | (空) | 设为 `1` 跳过分区前确认（CI 用） |

## 装上的东西

- Arch Linux base + linux 内核
- NetworkManager (开机 DHCP)
- openssh-server (开机自启)
- sudo, base-devel, git, vim, zsh, tmux, fzf, ripgrep, jq
- BlackArch repo + keyring (严格隔离模式 `Usage = Install Search`)

## 装完之后

```bash
# 装无线工具
sudo pacman -S blackarch/aircrack-ng blackarch/wifite blackarch/hcxdumptool

# 装蓝牙工具
sudo pacman -S blackarch/bluez blackarch/bettercap
```

License: MIT
