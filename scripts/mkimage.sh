#!/usr/bin/env bash
set -euo pipefail
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

DEVICE="${1:?usage: mkimage.sh <device>}"
HOST_APK="$HOST_DIR/usr/sbin/apk"
OUT="$PORTS_DIR/out/images/$DEVICE-$ARCH"
WORK="$STATE_DIR/image-$DEVICE-$ARCH"
ROOT="$WORK/rootfs"
RAMDISK="$WORK/ramdisk"
DATA_MB="${DATA_MB:-256}"

rm -rf "$WORK"
mkdir -p "$ROOT/etc/apk/keys" "$RAMDISK" "$OUT"
cp "$KEYS_DIR"/*.pub "$ROOT/etc/apk/keys/"

fakeroot -- bash -euo pipefail -c '
"$1" --root "$2" --arch "$3" --keys-dir "$4" --repository "$5" \
	--initdb --no-scripts --no-cache add "device-$6"
rm -rf "$2/var/cache/apk"
size=$(( $(du -sm "$2" | cut -f1) * 13 / 10 + 64 ))
mkfs.ext4 -q -F -L system -E root_owner=0:0 -d "$2" "$7/system.ext4" "${size}M"
mkfs.ext4 -q -F -L data "$7/data.ext4" "$8M"
' _ "$HOST_APK" "$ROOT" "$ARCH" "$KEYS_DIR" "$PORTS_DIR/out/packages" "$DEVICE" "$WORK" "$DATA_MB"

mkdir -p "$RAMDISK"/{dev,proc,sys,mnt,debug_ramdisk,second_stage_resources,metadata,system,lib/modules}
cp "$ROOT/init" "$RAMDISK/init"
cp "$ROOT"/vendor/etc/fstab.* "$RAMDISK/" 2>/dev/null || true
cp "$ROOT"/vendor/lib/modules/* "$RAMDISK/lib/modules/" 2>/dev/null || true
(cd "$RAMDISK" && find . -print0 | LC_ALL=C sort -z |
	cpio --null -o -H newc -R 0:0 --quiet | gzip -9n) > "$OUT/ramdisk.img"
cp "$WORK/system.ext4" "$OUT/system.img"
if [ ! -e "$ROOT/boot/kernel" ]; then
	echo ">>> $OUT: ramdisk.img system.img"
	exit 0
fi
cp "$ROOT/boot/kernel" "$ROOT/boot/cmdline" "$OUT/"

sys_mb=$(( $(stat -c %s "$WORK/system.ext4") / 1048576 ))
disk="$OUT/disk.img"
rm -f "$disk"
truncate -s $(( sys_mb + DATA_MB + 8 ))M "$disk"
sgdisk -o -a 2048 \
	-n 1:2048:+${sys_mb}M -c 1:system \
	-n 2:0:0 -c 2:data "$disk" >/dev/null
start() { sgdisk -i "$1" "$disk" | sed -n 's/^First sector: \([0-9]*\).*/\1/p'; }
dd if="$WORK/system.ext4" of="$disk" bs=512 seek="$(start 1)" conv=notrunc status=none
dd if="$WORK/data.ext4" of="$disk" bs=512 seek="$(start 2)" conv=notrunc status=none
echo ">>> $OUT: kernel ramdisk.img disk.img ($(du -h "$disk" | cut -f1))"
