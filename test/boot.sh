#!/bin/sh
# Boots disk.raw in QEMU as the only disk, the way an EC2 instance boots the AMI.
#   1. With /stage0.true: GRUB loads stage 0, the memory OS. It must reach multi-user.target from
#      RAM and get a DHCP address, and systemd-timesyncd must ask 169.254.169.123 for the time.
#   2. Without /stage0.true and with stage 1 files: GRUB must load the stage 1 kernel.
# usage: test/boot.sh [dir with disk.raw]     QEMU_MEM=<MB of RAM>, default 2048
set -eu
disk=${1:-out}/disk.raw
kvm=""
[ -w /dev/kvm ] && kvm="-enable-kvm -cpu host"

boot() {  # boot <disk> <log>: start QEMU with the serial console in <log>. Disk writes are discarded.
  # shellcheck disable=SC2086
  qemu-system-x86_64 $kvm -m "${QEMU_MEM:-2048}" -display none -no-reboot -snapshot -serial "file:$2" \
    -drive "file=$1,if=none,id=d0,format=raw" -device nvme,drive=d0,serial=disk0 \
    -netdev user,id=n0 -device virtio-net-pci,netdev=n0 &
  qemu=$!
}

expect() {  # expect <name> <log> <pattern>...: wait until every pattern is in the log
  name=$1 log=$2
  shift 2
  for _ in $(seq 300); do
    found=1
    for p in "$@"; do grep -q -- "$p" "$log" || found=0; done
    [ "$found" = 1 ] && break
    grep -q 'Kernel panic' "$log" && break
    kill -0 "$qemu" 2>/dev/null || break
    sleep 2
  done
  kill "$qemu" 2>/dev/null || true
  wait "$qemu" 2>/dev/null || true
  if [ "$found" != 1 ]; then
    cat "$log"
    echo "FAIL: $name" >&2
    exit 1
  fi
  echo "PASS: $name"
}

log=$(mktemp)
boot "$disk" "$log"
# QEMU cannot reach 169.254.169.123, so timesyncd says it timed out. On EC2 it says it contacted it.
expect "with stage0.true, GRUB boots stage 0 from RAM with a DHCP address and asks 169.254.169.123 for the time" "$log" \
  'BOOT_IMAGE=/stage0-vmlinuz console=ttyS0 kho=off selinux=0' 'Reached target multi-user.target' 'DHCPv4 address' \
  'systemd-timesyncd.* 169\.254\.169\.123:123'

# The disk as stage 0 leaves it after an install: no stage0.true, and stage 1 files in place.
# Here the stage 1 files are those of stage 0.
stage1=$(mktemp)
cp --sparse=always "$disk" "$stage1"
debugfs -w "$stage1?offset=1048576" -f - >/dev/null <<CMDS
rm /stage0.true
ln /stage0-vmlinuz /stage1-vmlinuz
ln /stage0-initrd.img /stage1-initrd.img
CMDS
log=$(mktemp)
boot "$stage1" "$log"
expect "without stage0.true, GRUB boots stage 1" "$log" \
  'BOOT_IMAGE=/stage1-vmlinuz console=ttyS0 kho=off selinux=0' 'Reached target multi-user.target'
