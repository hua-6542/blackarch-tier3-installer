#!/bin/bash
# rescue-grub.sh — VM 从 ISO 启动后跑这个把硬盘装好的系统救回来
# 用法（VM Live shell 里 root 跑）：
#   sudo bash rescue-grub.sh
#   或一行从宿主 HTTP server 拉:
#   curl http://192.168.122.1:8000/rescue-grub.sh | sudo bash

set -eu

echo "=== 1. 起网（如已起会跳过）==="
ip link set enp1s0 up 2>/dev/null || true
dhcpcd enp1s0 2>&1 | tail -3 &
sleep 5

echo "=== 2. 挂载已装系统 ==="
mount /dev/vda1 /mnt
echo "  /mnt:"
ls /mnt | head -10

echo "=== 3. 验证内核存在 ==="
if [ ! -f /mnt/boot/vmlinuz-linux ]; then
  echo "  ✗ /boot/vmlinuz-linux 不存在！装机时 linux 包没装上"
  echo "  补救：chroot 里重装 linux 包"
  arch-chroot /mnt pacman -S --noconfirm linux linux-firmware
fi
ls -lh /mnt/boot/

echo "=== 4. 重装 GRUB + 生成 grub.cfg ==="
arch-chroot /mnt grub-install --target=i386-pc --recheck /dev/vda 2>&1 | tail -5
arch-chroot /mnt grub-mkconfig -o /boot/grub/grub.cfg 2>&1 | tail -20

echo "=== 5. 验证 grub.cfg 内容 ==="
echo "  menuentry 数量: $(grep -c 'menuentry ' /mnt/boot/grub/grub.cfg)"
echo "  linux 内核引用: $(grep -c 'linux ' /mnt/boot/grub/grub.cfg)"
echo "  initrd 引用: $(grep -c 'initrd ' /mnt/boot/grub/grub.cfg)"

echo "=== 6. 验证 MBR ==="
xxd /dev/vda | head -1
echo "  (前 4 字节应是 eb63 90... 表示 GRUB stage 1 装上)"

echo "=== 7. 卸载 ==="
umount -R /mnt

echo
echo "✓ 救援完成，关机：sudo poweroff"
echo "  关机后宿主跑：ba-doctor vm eject 然后 ba-doctor vm start"
