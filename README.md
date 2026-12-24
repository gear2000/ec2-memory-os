# ec2-memory-os

The memory OS is a small Ubuntu 26.04 that runs entirely from RAM on a Nitro EC2 instance.
It has the AWS kernel, systemd, systemd-networkd with DHCP, and the AWS SSM agent.

It is built from a Dockerfile, so it exists in two forms:

- an OCI image, `gear2000/ec2-memory-os` on Docker Hub, public. Add a layer on top of it for more behaviour.
- two boot files, `vmlinuz` and `initrd.img`. `initrd.img` holds the whole root filesystem.

## Build and test

```
task build   # writes out/vmlinuz and out/initrd.img
task test    # boots them in QEMU with no disk
```

## Booting it

Load `vmlinuz` and `initrd.img` with this kernel argument:

```
kho=off
```

Without `kho=off` the kernel reserves most of a small machine's RAM and the OS fails to unpack.
The machine needs 2 GB of RAM: the OS is about 425 MB unpacked, and its root filesystem is capped at half of RAM.

## Not built yet

- The 2 GB disk with GRUB, and the AMI made from it.
- Reading S3 to decide what to install.
