#!/bin/sh
# Takes out of the memory OS what it never uses. At every boot GRUB reads all of it through the BIOS, and
# the kernel unpacks it into RAM. Every package stays, so apt and dpkg work as usual.
# The Dockerfile runs it in the layer of the installation: after a later layer the OCI image would still
# have the files.
set -eu
version=$(ls /lib/modules)
cd "/lib/modules/$version"

# Drivers, by class, of hardware that an instance does not have or that no repair needs, and the archive of
# the kernel headers. A module that one of the others needs stays: modules.dep names all that a module needs.
drop='^kernel/(kernel/kheaders|(net/(bluetooth|mac80211|wireless)|drivers/(bluetooth|comedi|gpu|hid|hwmon|iio'
drop="$drop|input|media|mtd|platform|staging|usb|video|net/(ethernet|wireless)|scsi/[^/]+))/)"
keep='drivers/(net/ethernet/amazon|scsi/device_handler)/'
awk -F: -v drop="$drop" -v keep="$keep" \
  '$1 !~ drop || $1 ~ keep {print $1; gsub(" ", "\n", $2); print $2}' modules.dep > /tmp/keep
find kernel -name '*.ko*' | grep -vxF -f /tmp/keep | xargs rm
rm /tmp/keep
depmod "$version"
# What an operator repairs a machine with. The build fails if one of them is gone.
modprobe -S "$version" -n -a ext4 xfs btrfs vfat isofs nfs cifs overlay loop fuse nvme ena virtio_net \
  dm_mod dm_crypt dm_snapshot dm_thin_pool dm_multipath raid0 raid1 raid10 raid456 iscsi_tcp nbd bonding \
  vxlan wireguard nf_tables ip_tables

# CPU microcode, which the host loads, and the names of PCI and USB hardware for udev.
rm -rf /usr/lib/firmware /usr/lib/udev/hwdb.bin /usr/lib/udev/hwdb.d
