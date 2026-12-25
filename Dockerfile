# The memory OS: Ubuntu 26.04 that runs entirely from RAM on a Nitro EC2 instance.
#
#   --target os    the OCI image. Add a layer on top of it for more behaviour.
#   --target boot  vmlinuz, initrd.img and disk.raw.
#                  initrd.img holds the whole root filesystem of "os".
#                  disk.raw is Disk 0: GRUB, the two files as stage 0, and the flag stage0.true.
#   --target pack  the image that makes those three files from a root filesystem.

FROM ubuntu:26.04 AS os
ARG TARGETARCH
ENV DEBIAN_FRONTEND=noninteractive
LABEL org.opencontainers.image.source=https://github.com/gear2000/ec2-memory-os
# linux-image-aws builds an initrd of its own in /boot. GRUB never loads it, so it is removed.
# slim.sh takes out the drivers and the firmware that a memory OS on EC2 never uses.
RUN --mount=type=bind,source=slim.sh,target=/slim.sh \
    apt-get update \
 && apt-get install -y --no-install-recommends \
      linux-image-aws systemd systemd-sysv systemd-resolved systemd-timesyncd udev \
      iproute2 ca-certificates curl sudo \
 && curl -fsSLo /tmp/ssm.deb \
      "https://s3.amazonaws.com/ec2-downloads-windows/SSMAgent/latest/debian_${TARGETARCH}/amazon-ssm-agent.deb" \
 && dpkg -i /tmp/ssm.deb \
 && rm -rf /tmp/ssm.deb /var/lib/apt/lists/* /boot/initrd.img* \
 && sh /slim.sh
COPY rootfs/ /
# The kernel runs /init from the initramfs. An empty machine-id makes each boot generate its own.
RUN systemctl enable systemd-networkd systemd-resolved systemd-timesyncd amazon-ssm-agent \
 && ln -s usr/lib/systemd/systemd /init \
 && : > /etc/machine-id

# The tools and GRUB files that turn a root filesystem into boot files. It is pushed as the tag
# "pack", so that an image built on top of "os" makes its own boot files the same way.
FROM ubuntu:26.04 AS pack
RUN apt-get update \
 && apt-get install -y --no-install-recommends cpio zstd grub-pc-bin grub-common fdisk \
 && rm -rf /var/lib/apt/lists/*
COPY grub/ /grub/
COPY pack.sh /usr/local/bin/pack

FROM pack AS packed
RUN --mount=type=bind,from=os,target=/os pack /os /out

FROM scratch AS boot
COPY --from=packed /out/ /
