#!/bin/sh
# Boots vmlinuz and initrd.img in QEMU with no disk.
# Passes when systemd reaches multi-user.target and systemd-networkd gets a DHCP address.
# usage: test/boot.sh [dir with vmlinuz and initrd.img]     QEMU_MEM=<MB of RAM>, default 2048
set -eu
out=${1:-out}
log=$(mktemp)
# kho=off: the Ubuntu 26.04 AWS kernel reserves memory for kexec handover, sized from the
# initramfs file. That is 1.2 GB of a 2 GB machine, and the OS then fails to unpack into RAM.
# The root filesystem is a tmpfs capped at half of RAM, so the memory OS needs 2 GB of RAM.
kvm=""
[ -w /dev/kvm ] && kvm="-enable-kvm -cpu host"

# shellcheck disable=SC2086
qemu-system-x86_64 $kvm -m "${QEMU_MEM:-2048}" -display none -no-reboot -serial "file:$log" \
  -kernel "$out/vmlinuz" -initrd "$out/initrd.img" \
  -append "console=ttyS0 kho=off systemd.journald.forward_to_console=1" \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 &
qemu=$!

result=1
for _ in $(seq 300); do
  if grep -q 'Reached target multi-user.target' "$log" && grep -q 'DHCPv4 address' "$log"; then
    result=0
    break
  fi
  grep -q 'Kernel panic' "$log" && break
  kill -0 "$qemu" 2>/dev/null || break
  sleep 2
done
kill "$qemu" 2>/dev/null || true

if [ "$result" -ne 0 ]; then
  cat "$log"
  echo "FAIL: the memory OS did not reach multi-user.target with a DHCP address" >&2
fi
exit "$result"
