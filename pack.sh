#!/bin/bash
# Turns the root filesystem of a memory OS into its boot files.
# usage: pack <rootfs> <out>
#   <out>/vmlinuz      the kernel in <rootfs>/boot
#   <out>/initrd.img   the whole of <rootfs>, except /boot
#   <out>/disk.raw     Disk 0: GRUB, the two files as stage 0, and the flag stage0.true. No stage 1.
set -euo pipefail
os=$1 out=$2
mkdir -p "$out"
install -m 644 "$os"/boot/vmlinuz-* "$out/vmlinuz"

# ponytail: every kernel module is packed. Prune /lib/modules when the RAM size matters.
cd "$os"
find . -path './boot/*' -prune -o -print | cpio -o -H newc --quiet | zstd -19 -T0 > "$out/initrd.img"

# Disk 0: one ext4 partition labelled BOOT_CTRL, and GRUB for BIOS boot in front of it.
# The two ext4 features are left out so that older target kernels can still write to this disk.
# ponytail: BIOS boot only, which every x86 Nitro instance has. Graviton needs an EFI GRUB added.
mkdir -p /disk0/grub
cp "$out/vmlinuz" /disk0/stage0-vmlinuz
cp "$out/initrd.img" /disk0/stage0-initrd.img
cp /grub/grub.cfg /disk0/grub/grub.cfg
touch /disk0/stage0.true
truncate -s 2047M /part.img
mkfs.ext4 -q -L BOOT_CTRL -O ^orphan_file,^metadata_csum_seed -d /disk0 /part.img
truncate -s 2G "$out/disk.raw"
echo 'start=2048, type=83, bootable' | sfdisk -q --label dos "$out/disk.raw"
dd if=/part.img of="$out/disk.raw" bs=1M seek=1 conv=notrunc,sparse status=none
grub-mkimage -O i386-pc -o /core.img -p '(hd0,msdos1)/grub' -c /grub/early.cfg \
  biosdisk part_msdos ext2 search_label configfile normal linux test serial terminal echo
dd if=/usr/lib/grub/i386-pc/boot.img of="$out/disk.raw" bs=446 count=1 conv=notrunc status=none
dd if=/core.img of="$out/disk.raw" bs=512 seek=1 conv=notrunc status=none
rm -rf /part.img /core.img /disk0
