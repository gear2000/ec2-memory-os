#!/bin/sh
# Boots disk.raw in QEMU as the only disk, the way an EC2 instance boots the AMI.
#   1. With /memory-os.true: GRUB loads the memory OS. It must reach multi-user.target from RAM
#      and get a DHCP address, and systemd-timesyncd must ask 169.254.169.123 for the time.
#   2. Without /memory-os.true and with a target kernel: GRUB must load the target kernel.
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
expect "with memory-os.true, GRUB boots the memory OS from RAM with a DHCP address and asks 169.254.169.123 for the time" "$log" \
  'BOOT_IMAGE=/memory-os-vmlinuz .*selinux=0' 'Reached target multi-user.target' 'DHCPv4 address' 'systemd-timesyncd.* 169\.254\.169\.123:123'

# The same disk as a target OS leaves it: no memory-os.true, and a target kernel in place.
target=$(mktemp)
cp --sparse=always "$disk" "$target"
debugfs -w "$target?offset=1048576" -f - >/dev/null <<CMDS
rm /memory-os.true
ln /memory-os-vmlinuz /target-vmlinuz
ln /memory-os-initrd.img /target-initrd.img
CMDS
log=$(mktemp)
boot "$target" "$log"
expect "without memory-os.true, GRUB boots the target kernel" "$log" \
  'BOOT_IMAGE=/target-vmlinuz root=LABEL=TARGET_ROOT'
