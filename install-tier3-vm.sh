#!/bin/bash
# install-tier3-vm.sh
#
# 在 Arch Linux Live ISO 里跑，把当前 VM 的磁盘装成「BlackArch base 系统」。
#
# 设计前提:
#   - 已经在最新 Arch 官方 ISO 的 Live 环境（archiso）里启动
#   - 目标 VM 用 SeaBIOS（不是 UEFI），单盘 /dev/vda（libvirt virtio）
#   - 默认全盘抹掉、单分区 ext4
#   - 装完 base + NetworkManager + sshd + sudo + BlackArch repo
#   - 不装任何桌面环境（headless 设计）
#
# 用法（在 VM 内 Live shell 里）:
#   curl -fsSL https://raw.githubusercontent.com/<你的GH用户>/<repo>/main/install-tier3-vm.sh -o install.sh
#   sudo bash install.sh
#
# 或者一行管道（生产场景慎用，无 -o 没法回看）:
#   curl -fsSL https://raw.githubusercontent.com/<你的GH用户>/<repo>/main/install-tier3-vm.sh | sudo bash
#
# 环境变量可覆盖默认值:
#   TARGET_DISK=/dev/vda      目标盘
#   HOSTNAME=ba-tier3         主机名
#   USERNAME=karen            登录用户
#   TIMEZONE=Asia/Shanghai    时区
#   MIRROR_COUNTRY=China      mirror 区域
#   SKIP_CONFIRM=1            跳过分区前的确认（CI 用）
#
set -euo pipefail

# ── 配置（可被环境变量覆盖）──
# 注意：HOSTNAME 和 USERNAME 是 bash 内置变量，不能直接用！
# bash 启动时会自动给 \$HOSTNAME 设当前主机名、\$USERNAME 设当前用户名。
# 我们用 TARGET_* 前缀避开冲突。
TARGET_DISK="${TARGET_DISK:-/dev/vda}"
TARGET_HOSTNAME="${TARGET_HOSTNAME:-ba-tier3}"
TARGET_USER="${TARGET_USER:-karen}"
TIMEZONE="${TIMEZONE:-Asia/Shanghai}"
LOCALE_CN="zh_CN.UTF-8"
LOCALE_EN="en_US.UTF-8"

# ── 颜色 ──
RED=$'\e[31m'; GREEN=$'\e[32m'; YELLOW=$'\e[33m'; CYAN=$'\e[36m'; BOLD=$'\e[1m'; RESET=$'\e[0m'
say()  { printf "%s▶%s %s\n" "$CYAN" "$RESET" "$*"; }
ok()   { printf "%s✓%s %s\n" "$GREEN" "$RESET" "$*"; }
warn() { printf "%s!%s %s\n" "$YELLOW" "$RESET" "$*"; }
err()  { printf "%s✗%s %s\n" "$RED" "$RESET" "$*" >&2; }
die()  { err "$*"; exit 1; }
hr()   { printf '────────────────────────────────────────────\n'; }

# ── 1. 前置检查 ──
say "${BOLD}1. 前置检查${RESET}"
hr
[ "$EUID" -eq 0 ] || die "需要 root，前面加 sudo"
[ -f /run/archiso/bootmnt/arch/boot/syslinux/archiso_pxe.cfg ] || \
  [ -d /run/archiso ] || \
  warn "不像在 Arch Live ISO 里——继续可能出问题"
[ -b "$TARGET_DISK" ] || die "目标盘 $TARGET_DISK 不存在，用 lsblk 看实际名"
command -v pacstrap >/dev/null || die "缺 pacstrap，确认是 Arch ISO"
command -v arch-chroot >/dev/null || die "缺 arch-chroot"
ping -c 1 -W 3 mirrors.tuna.tsinghua.edu.cn >/dev/null 2>&1 || \
  die "网络不通，先 ip link / dhcpcd 起来"
ok "前置 OK (盘=$TARGET_DISK 主机名=$TARGET_HOSTNAME 用户=$TARGET_USER)"

# ── 2. 用户确认（破坏性操作）──
echo
say "${BOLD}2. 操作摘要${RESET}"
hr
cat <<EOF
  ${YELLOW}${BOLD}WARNING${RESET}：以下盘的全部数据将被销毁
  $(lsblk "$TARGET_DISK" 2>&1)

  装上的:
    - Arch Linux base + linux 内核
    - NetworkManager (开机自动 DHCP)
    - openssh-server (开机自启)
    - sudo, base-devel, git, vim, zsh
    - BlackArch repo + keyring (装完可直接 pacman -S 任何 BA 工具)

  系统主机名: $TARGET_HOSTNAME
  登录用户:   $TARGET_USER (wheel 组，sudo 免密)
  时区:       $TIMEZONE
  Locale:     $LOCALE_CN + $LOCALE_EN
  Bootloader: GRUB (BIOS)
EOF
if [ "${SKIP_CONFIRM:-}" != "1" ]; then
  echo
  read -rp "${BOLD}继续? (输入 yes 确认): ${RESET}" confirm
  [ "$confirm" = "yes" ] || die "取消"
fi

# 让用户提前设密码，避免 chroot 里再来一次交互卡住
echo
say "设 root 密码（直接回车 = 用 toor 占位）："
read -rsp "root password: " ROOT_PW || true; echo
ROOT_PW="${ROOT_PW:-toor}"
echo
say "设 $TARGET_USER 密码（直接回车 = 用 $TARGET_USER 占位）："
read -rsp "$TARGET_USER password: " USER_PW || true; echo
USER_PW="${USER_PW:-$TARGET_USER}"
ok "凭据已收"

# ── 3. 配镜像（国内）──
echo
say "${BOLD}3. 配 Arch 镜像列表${RESET}"
hr
cat > /etc/pacman.d/mirrorlist <<'EOF'
Server = https://mirrors.tuna.tsinghua.edu.cn/archlinux/$repo/os/$arch
Server = https://mirrors.ustc.edu.cn/archlinux/$repo/os/$arch
Server = https://mirrors.aliyun.com/archlinux/$repo/os/$arch
Server = https://mirrors.nju.edu.cn/archlinux/$repo/os/$arch
EOF
pacman -Sy --noconfirm 2>&1 | tail -3
ok "镜像就绪"

# ── 4. 分区 ──
echo
say "${BOLD}4. 分区 $TARGET_DISK${RESET}"
hr
# 清零开头和末尾的分区表，再用 sfdisk 写新表（MBR / DOS）
sgdisk --zap-all "$TARGET_DISK" 2>&1 | tail -3 || true
wipefs -af "$TARGET_DISK"
# 用 sfdisk 写 MBR 表：全盘一个 Linux 分区
echo ',+,L,*' | sfdisk --no-reread --no-tell-kernel "$TARGET_DISK"
partprobe "$TARGET_DISK"
sleep 1

PART="${TARGET_DISK}1"
[ -b "$PART" ] || die "分区 $PART 没出来"

say "格式化 ext4..."
mkfs.ext4 -F -L root "$PART" 2>&1 | tail -3
ok "$PART (ext4) 就绪"

# ── 5. 挂载 + pacstrap ──
echo
say "${BOLD}5. 装 base 系统${RESET}"
hr
mount "$PART" /mnt
pacstrap -K /mnt \
  base linux linux-firmware \
  grub \
  networkmanager openssh \
  sudo vim zsh git base-devel \
  python python-pip curl wget \
  htop tmux fzf ripgrep jq
ok "base 系统就位"

# 生成 fstab
genfstab -U /mnt > /mnt/etc/fstab
ok "fstab 已生成"

# ── 6. chroot 配置 ──
echo
say "${BOLD}6. 配置目标系统${RESET}"
hr

# 把镜像列表和 install.sh 后续会用到的文件传进 chroot
cp /etc/pacman.d/mirrorlist /mnt/etc/pacman.d/mirrorlist

# 在 chroot 里跑配置脚本
arch-chroot /mnt /bin/bash <<CHROOT_EOF
set -euo pipefail

# 时区
ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc

# Locale
sed -i 's/^#\($LOCALE_CN UTF-8\)/\1/' /etc/locale.gen
sed -i 's/^#\($LOCALE_EN UTF-8\)/\1/' /etc/locale.gen
locale-gen
echo "LANG=$LOCALE_EN" > /etc/locale.conf

# 主机名
echo "$TARGET_HOSTNAME" > /etc/hostname
cat > /etc/hosts <<HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   $TARGET_HOSTNAME.localdomain $TARGET_HOSTNAME
HOSTS

# root 密码
echo "root:$ROOT_PW" | chpasswd

# 加用户 + sudo 免密
useradd -m -G wheel,users,storage,power -s /bin/zsh "$TARGET_USER"
echo "$TARGET_USER:$USER_PW" | chpasswd
echo "$TARGET_USER ALL=(ALL) NOPASSWD: ALL" > "/etc/sudoers.d/$TARGET_USER"
chmod 440 "/etc/sudoers.d/$TARGET_USER"

# GRUB (BIOS)
grub-install --target=i386-pc --recheck --debug "$TARGET_DISK" 2>&1 | tail -10
grub-mkconfig -o /boot/grub/grub.cfg

# 验证 MBR 真有引导代码（前 446 字节不能全 0）
mbr_first_bytes=\$(dd if="$TARGET_DISK" bs=1 count=4 status=none | xxd -p)
if [ "\$mbr_first_bytes" = "00000000" ]; then
  echo "✗ MBR 仍是空的，grub-install 没真把代码写进去！"
  echo "  dd 头几字节: \$mbr_first_bytes"
  echo "  这次安装大概率不能 boot，请检查 grub-install 上面的输出"
  exit 1
else
  echo "✓ MBR 引导代码已写入（前 4 字节: \$mbr_first_bytes）"
fi

# 启用必备服务
systemctl enable NetworkManager.service
systemctl enable sshd.service

# 关防火墙占用 sshd 端口的可能（base 没装 ufw/iptables，跳过）

# 装 BlackArch keyring + repo
cd /tmp
curl -fsSL -o strap.sh https://blackarch.org/strap.sh
EXPECTED_SHA="00688950aaf5e5804d2abebb8d3d3ea1d28525ed"
ACTUAL_SHA=\$(sha1sum strap.sh | awk '{print \$1}')
if [ "\$ACTUAL_SHA" != "\$EXPECTED_SHA" ]; then
  echo "WARNING: strap.sh SHA1 漂移 (内置=\$EXPECTED_SHA 实际=\$ACTUAL_SHA)"
  echo "去 https://blackarch.org/downloads.html 核对，30 秒后继续..."
  sleep 30
fi
bash strap.sh

# 把 BlackArch 仓库设成严格隔离（跟宿主 Tier 1 设计一致）
if grep -q '^\[blackarch\]' /etc/pacman.conf; then
  if ! grep -A2 '^\[blackarch\]' /etc/pacman.conf | grep -q 'Usage'; then
    sed -i '/^\[blackarch\]/a Usage = Install Search' /etc/pacman.conf
  fi
fi

# 配 BlackArch 镜像（国内）
# 两层 heredoc 嵌套：外层 <<CHROOT_EOF（不带引号）会展开 \$repo
# 所以必须用 \\\$ 让外层 bash 写入 \$，内层 chroot bash 再用 <<'MIRROR' 让 \$repo 保留
cat > /etc/pacman.d/blackarch-mirrorlist <<'MIRROR'
Server = https://mirrors.tuna.tsinghua.edu.cn/blackarch/\$repo/os/\$arch
Server = https://mirrors.ustc.edu.cn/blackarch/\$repo/os/\$arch
Server = https://mirrors.nju.edu.cn/blackarch/\$repo/os/\$arch
Server = https://mirrors.aliyun.com/blackarch/\$repo/os/\$arch
MIRROR

# 同步 BA db
pacman -Sy --noconfirm 2>&1 | tail -3 || true

echo "  ✓ chroot 配置完成"
CHROOT_EOF

ok "chroot 配置就绪"

# ── 7. 清理 + 提示重启 ──
echo
say "${BOLD}7. 清理${RESET}"
hr
umount -R /mnt
ok "已卸载"

hr
ok "${BOLD}装机完成${RESET}"
cat <<EOF

  ▶ 现在做这些（${BOLD}在宿主${RESET}）:
      ba-doctor vm eject              # 弹掉 Live ISO
      ba-doctor vm stop --force       # 强关 Live
      ba-doctor vm start              # 从 qcow2 引导真系统
      virsh -c qemu:///system net-dhcp-leases default   # 看 VM IP

  ▶ 然后 SSH 进真系统:
      ssh $TARGET_USER@<VM 的 IP>        # 密码 = 你刚才设的 $TARGET_USER 密码

  ▶ 在真系统里随便装 BA 工具:
      sudo pacman -S blackarch/aircrack-ng
      sudo pacman -S blackarch/wifite
      sudo pacman -S blackarch/bluez
      ...

  ▶ 想批量装无线/蓝牙工具，可以拉宿主 BlackArch 那个工具集脚本：
      curl http://192.168.122.1:8000/install-tier3-tools.sh -O
      (前提：宿主先 cd ~/BlackArch/etc/vm && python -m http.server 8000)

EOF
