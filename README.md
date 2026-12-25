# ec2-memory-os

The memory OS is a small Ubuntu 26.04 that runs entirely from RAM on a Nitro EC2 instance.
It has the AWS kernel, systemd, systemd-networkd with DHCP, the AWS SSM agent, and systemd-timesyncd, which takes the time from the Amazon Time Sync Service at `169.254.169.123`.

It is built from a Dockerfile, so it exists in three forms:

- an OCI image, `config0/ec2-memory-os` on Docker Hub, public. Add a layer on top of it for more behaviour.
- two boot files, `vmlinuz` and `initrd.img`. `initrd.img` holds the whole root filesystem.
- `disk.raw`, a 2 GB disk image of disk 0 with this OS as stage 0, ready to become an AMI.

The tags `disk` and `<commit>-disk` of `config0/ec2-memory-os` are an image that holds only `vmlinuz`, `initrd.img` and `disk.raw`.

An image built on top of it makes its own boot files with `config0/ec2-memory-os:pack`:

```
FROM docker.io/config0/ec2-memory-os AS os
RUN ...

FROM docker.io/config0/ec2-memory-os:pack AS packed
RUN --mount=type=bind,from=os,target=/os pack /os /out
```

## What it leaves out

At every boot GRUB reads all of `initrd.img` through the BIOS, and the kernel unpacks it into RAM. So `slim.sh` takes out what
a memory OS on EC2 never uses: the drivers for graphics, video capture, wireless, USB, input devices, sensors and flash chips,
those for the network cards and SCSI adapters of other vendors, the archive of the kernel headers, CPU microcode, which the
host loads, and the hardware names of udev. `initrd.img` is then about 130 MB and not 226 MB.

Every package stays, so `apt` works as usual. All modules for NVMe, software RAID, device mapper, iSCSI, filesystems, network
protocols, ENA and EFA stay too, and the build fails if one that a repair needs is gone. The drivers that are taken out are in
the Ubuntu package `linux-modules-<kernel version>`.

## Disk 0

Disk 0 has one ext4 partition labelled `BOOT_CTRL` and GRUB for BIOS boot. It holds the boot files of stage 0 and stage 1,
and GRUB reads `grub/grub.cfg`, which nothing rewrites:

```
if [ -e /stage0.true ]; then
  linux /stage0-vmlinuz console=ttyS0 kho=off selinux=0 systemd.journald.forward_to_console=1
  initrd /stage0-initrd.img
else
  linux /stage1-vmlinuz console=ttyS0 kho=off selinux=0 systemd.journald.forward_to_console=1
  initrd /stage1-initrd.img
fi
boot
```

- Stage 0 is this memory OS, or an image built on top of it such as
  [ec2-install-boot](https://github.com/gear2000/ec2-install-boot), which holds the logic.
- Stage 1 is a small memory OS of the target system, which ec2-install-boot writes to disk 0. It enters
  stage 2, the OS on the disk labelled `TARGET_ROOT`, by switch root, or creates `/stage0.true` and reboots.
- `kho=off`: the Ubuntu 26.04 AWS kernel reserves memory for kexec handover, sized from the initrd. That is
  1.2 GB of a 2 GB machine, and the OS then fails to unpack into RAM. Other kernels pass the unknown
  argument on to init, which ignores it.
- `selinux=0`: stage 2 runs on the kernel of stage 1 after the switch root, so it keeps this command line,
  and files written from an OCI image carry no SELinux labels.

`disk.raw` ships with `/stage0.true` and without stage 1, so a new instance boots stage 0.

The machine needs 2 GB of RAM: the memory OS is about 300 MB unpacked, and its root filesystem is capped at half of RAM.

## Build and test

```
task build   # writes out/vmlinuz, out/initrd.img and out/disk.raw
task test    # boots out/disk.raw in QEMU, once with stage0.true, and once without it and with stage 1 files
```

## Proven and not proven

- Proven on one `t3.small` in ap-northeast-1 on 2026-12-25: the AMI that `task ami` of ec2-install-boot makes
  from its `disk.raw` (this OS with ec2-install-boot as stage 0, the same GRUB file) boots stage 0 while
  `/stage0.true` exists and stage 1 when it is gone, with `kho=off` and `selinux=0` on Ubuntu, Rocky 9 and
  Rocky 10 kernels.
- Not built: an AMI of this repository's own `disk.raw`.

Writing stage 1 and stage 2 from OCI images, directed by S3, is in
[ec2-install-boot](https://github.com/gear2000/ec2-install-boot).

License: Apache License 2.0, see [LICENSE](LICENSE).
