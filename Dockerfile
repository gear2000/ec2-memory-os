# The memory OS: Ubuntu 26.04 that runs entirely from RAM on a Nitro EC2 instance.
#
#   --target os    the OCI image. Add a layer on top of it for more behaviour.
#   --target boot  the two files GRUB loads: vmlinuz and initrd.img.
#                  initrd.img holds the whole root filesystem of "os".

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
RUN apt-get update && apt-get install -y --no-install-recommends cpio zstd
# ponytail: every kernel module is packed. Prune /lib/modules when the RAM size matters.
RUN --mount=type=bind,from=os,target=/os \
    mkdir /out \
 && install -m 644 /os/boot/vmlinuz-* /out/vmlinuz \
 && cd /os \
 && find . -path './boot/*' -prune -o -print | cpio -o -H newc --quiet | zstd -19 -T0 > /out/initrd.img

FROM scratch AS boot
COPY --from=pack /out/ /
