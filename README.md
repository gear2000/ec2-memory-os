# ec2-memory-os

The memory OS is a small Ubuntu 26.04 that runs entirely from RAM on a Nitro EC2 instance.
It has the AWS kernel, systemd, systemd-networkd with DHCP, the AWS SSM agent, and systemd-timesyncd, which takes the time from the Amazon Time Sync Service at `169.254.169.123`.

It is built from a Dockerfile, so it exists in three forms:

- an OCI image, `config0/ec2-memory-os` on Docker Hub, public. Add a layer on top of it for more behaviour.
- two boot files, `vmlinuz` and `initrd.img`. `initrd.img` holds the whole root filesystem.
- `disk.raw`, a 2 GB disk image of Disk 0, ready to become an AMI.

The tags `disk` and `<commit>-disk` of `config0/ec2-memory-os` are an image that holds only `vmlinuz`, `initrd.img` and `disk.raw`.

An image built on top of it makes its own boot files with `config0/ec2-memory-os:pack`:

```
FROM docker.io/config0/ec2-memory-os AS os
RUN ...

FROM docker.io/config0/ec2-memory-os:pack AS packed
RUN --mount=type=bind,from=os,target=/os pack /os /out
```

## Disk 0

Disk 0 has one ext4 partition labelled `BOOT_CTRL` and GRUB for BIOS boot. GRUB reads `grub/grub.cfg` on it:

- `/memory-os.true` exists: GRUB boots the memory OS from `/memory-os-vmlinuz` and `/memory-os-initrd.img`, with `selinux=0`. An OS that later runs on this kernel after a switch root keeps this command line, and files unpacked from an OCI image carry no SELinux labels.
- `/memory-os.true` is missing: GRUB boots `/target-vmlinuz` and `/target-initrd.img` with `root=LABEL=TARGET_ROOT`.

The image ships with `/memory-os.true`, so a new instance boots the memory OS.

The machine needs 2 GB of RAM: the memory OS is about 425 MB unpacked, and its root filesystem is capped at half of RAM.

## Build and test

```
task build   # writes out/vmlinuz, out/initrd.img and out/disk.raw
task test    # boots out/disk.raw in QEMU, once with memory-os.true and once without
```

## Not built yet

- The AMI made from `disk.raw`.

Writing a target OS from an OCI image, directed by S3, is in
[ec2-install-boot](https://github.com/gear2000/ec2-install-boot).

License: Apache License 2.0, see [LICENSE](LICENSE).
