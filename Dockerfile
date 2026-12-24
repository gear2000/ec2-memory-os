# The memory OS: Ubuntu 26.04 that runs entirely from RAM on a Nitro EC2 instance.
#
#   --target os    the OCI image. Add a layer on top of it for more behaviour.
#   --target boot  vmlinuz, initrd.img and disk.raw.
#                  initrd.img holds the whole root filesystem of "os".
#                  disk.raw is Disk 0: GRUB, the two files, and the file memory-os.true.

FROM ubuntu:26.04 AS os
ARG TARGETARCH
ENV DEBIAN_FRONTEND=noninteractive
LABEL org.opencontainers.image.source=https://github.com/gear2000/ec2-memory-os
# linux-image-aws builds an initrd of its own in /boot. GRUB never loads it, so it is removed.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      linux-image-aws systemd systemd-sysv systemd-resolved udev \
      iproute2 ca-certificates curl \
 && curl -fsSLo /tmp/ssm.deb \
      "https://s3.amazonaws.com/ec2-downloads-windows/SSMAgent/latest/debian_${TARGETARCH}/amazon-ssm-agent.deb" \
 && dpkg -i /tmp/ssm.deb \
 && rm -rf /tmp/ssm.deb /var/lib/apt/lists/* /boot/initrd.img*
COPY rootfs/ /
# The kernel runs /init from the initramfs. An empty machine-id makes each boot generate its own.
RUN systemctl enable systemd-networkd systemd-resolved amazon-ssm-agent \
 && ln -s usr/lib/systemd/systemd /init \
 && : > /etc/machine-id

FROM ubuntu:26.04 AS pack
RUN apt-get update \
 && apt-get install -y --no-install-recommends cpio zstd grub-pc-bin grub-common fdisk
# ponytail: every kernel module is packed. Prune /lib/modules when the RAM size matters.
RUN --mount=type=bind,from=os,target=/os \
    mkdir /out \
 && install -m 644 /os/boot/vmlinuz-* /out/vmlinuz \
 && cd /os \
 && find . -path './boot/*' -prune -o -print | cpio -o -H newc --quiet | zstd -19 -T0 > /out/initrd.img
# Disk 0: one ext4 partition labelled BOOT_CTRL, and GRUB for BIOS boot in front of it.
# The two ext4 features are left out so that older target kernels can still write to this disk.
# ponytail: BIOS boot only, which every x86 Nitro instance has. Graviton needs an EFI GRUB added.
COPY grub/ /grub/
RUN mkdir -p /disk0/grub \
 && cp /out/vmlinuz /disk0/memory-os-vmlinuz \
 && cp /out/initrd.img /disk0/memory-os-initrd.img \
 && cp /grub/grub.cfg /disk0/grub/grub.cfg \
 && touch /disk0/memory-os.true \
 && truncate -s 2047M /part.img \
 && mkfs.ext4 -q -L BOOT_CTRL -O ^orphan_file,^metadata_csum_seed -d /disk0 /part.img \
 && truncate -s 2G /out/disk.raw \
 && echo 'start=2048, type=83, bootable' | sfdisk -q --label dos /out/disk.raw \
 && dd if=/part.img of=/out/disk.raw bs=1M seek=1 conv=notrunc,sparse status=none \
 && grub-mkimage -O i386-pc -o /core.img -p '(hd0,msdos1)/grub' -c /grub/early.cfg \
      biosdisk part_msdos ext2 search_label configfile normal linux test serial terminal echo \
 && dd if=/usr/lib/grub/i386-pc/boot.img of=/out/disk.raw bs=446 count=1 conv=notrunc status=none \
 && dd if=/core.img of=/out/disk.raw bs=512 seek=1 conv=notrunc status=none \
 && rm -rf /part.img /disk0

FROM scratch AS boot
COPY --from=pack /out/ /
