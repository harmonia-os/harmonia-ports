#!/usr/bin/env bash
# Build a device's images the way Android's build does: install the device
# package into a target-files directory (ROOT, SYSTEM, META, IMAGES) and let
# releasetools (add_img_to_target_files, build_super_image) make the images.
#
# usage: mkimage.sh <device>
#
# device/<device>/misc_info.txt   releasetools board config (BoardConfig.mk equivalent)
# device/<device>/prebuilt-images.txt   stock images taken from extract-images.sh
# device/<device>/android-info.txt   optional board info, copied next to the images
set -euo pipefail
# Ownership of the installed files only exists inside one fakeroot session.
[ -n "${FAKEROOTKEY:-}" ] || exec fakeroot -- bash "$0" "$@"
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

DEVICE="${1:?usage: mkimage.sh <device>}"
DEV_DIR="$PORTS_DIR/device/$DEVICE"
PREBUILT="$STATE_DIR/prebuilt-images/$DEVICE"
OUT="$PORTS_DIR/out/images/$DEVICE-$ARCH"
WORK="$STATE_DIR/image-$DEVICE-$ARCH"
TF="$WORK/target_files"
ROOT="$WORK/rootfs"
IMGTOOLS="$HOST_DIR/lib/imgtools"

[ -f "$DEV_DIR/misc_info.txt" ] || { echo "missing $DEV_DIR/misc_info.txt" >&2; exit 1; }
export PATH="$HOST_BIN:$PATH"

rm -rf "$WORK" "$OUT"
mkdir -p "$ROOT/etc/apk/keys" "$TF"/{META,IMAGES} "$OUT"
cp "$KEYS_DIR"/*.pub "$ROOT/etc/apk/keys/"

echo ">>> installing device-$DEVICE"
"$HOST_DIR/usr/sbin/apk" --root "$ROOT" --arch "$ARCH" --keys-dir "$KEYS_DIR" \
	--repository "$PORTS_DIR/out/packages" --initdb --no-scripts --no-cache \
	add "device-$DEVICE"
rm -rf "$ROOT/var/cache/apk"

# Split the rootfs into target-files ROOT/ and SYSTEM/, keeping ownership in
# fs_config files as Android's fs_config tool would write them.
bash -euo pipefail -c '
cd "$1"
find . ! -path "./system" ! -path "./system/*" -printf "%P %U %G %#m\n" | sort > "$2/META/root_filesystem_config.txt"
find system -printf "%p %U %G %#m\n" | sort > "$2/META/filesystem_config.txt"
mkdir -p "$2/ROOT" "$2/SYSTEM"
cp -a system/. "$2/SYSTEM/"
tar -C . --exclude=./system -cf - . | tar -C "$2/ROOT" -xf -
' _ "$ROOT" "$TF"

# The first-stage ramdisk: init, the device fstab and its first-stage modules.
r="$WORK/RAMDISK"
mkdir -p "$r"/{dev,proc,sys,mnt,debug_ramdisk,second_stage_resources,metadata,system,lib/modules}
cp "$ROOT/init" "$r/init"
cp "$ROOT"/vendor/etc/fstab.* "$r/" 2>/dev/null || true
cp "$ROOT"/vendor/lib/modules/* "$r/lib/modules/" 2>/dev/null || true
if grep -qx "init_boot=true" "$DEV_DIR/misc_info.txt"; then
	mkdir -p "$TF/INIT_BOOT"
	cp -a "$WORK/RAMDISK" "$TF/INIT_BOOT/RAMDISK"
fi
mkbootfs "$WORK/RAMDISK" | gzip -9n > "$OUT/ramdisk.img"

# misc_info: the device's board config plus host tool locations.
sed "s|=external/avb/|=$IMGTOOLS/avb/|" "$DEV_DIR/misc_info.txt" > "$TF/META/misc_info.txt"
cat >> "$TF/META/misc_info.txt" <<EOF
mke2fs_config=$IMGTOOLS/ext4_utils/mke2fs.conf
EOF

if [ -f "$DEV_DIR/prebuilt-images.txt" ]; then
	while read -r img; do
		[ -n "$img" ] || continue
		[ -f "$PREBUILT/$img.img" ] || {
			echo "missing $PREBUILT/$img.img: run scripts/extract-images.sh $DEVICE <stock>" >&2
			exit 1
		}
		cp --sparse=always "$PREBUILT/$img.img" "$TF/IMAGES/$img.img"
	done < "$DEV_DIR/prebuilt-images.txt"
fi

echo ">>> add_img_to_target_files"
add_img_to_target_files --add_missing "$TF"

if grep -qx "build_super_partition=true" "$TF/META/misc_info.txt"; then
	echo ">>> build_super_image"
	build_super_image "$TF" "$TF/IMAGES/super.img"
	for p in $(sed -n 's/^dynamic_partition_list=//p' "$TF/META/misc_info.txt"); do
		rm -f "$TF/IMAGES/$p.img"
	done
fi

cp --sparse=always "$TF"/IMAGES/*.img "$OUT/"
cp "$TF/META/misc_info.txt" "$OUT/"
[ -f "$DEV_DIR/android-info.txt" ] && cp "$DEV_DIR/android-info.txt" "$OUT/"
[ -e "$ROOT/boot/kernel" ] && cp "$ROOT/boot/kernel" "$ROOT/boot/cmdline" "$OUT/"
echo ">>> $OUT:"
ls "$OUT"
