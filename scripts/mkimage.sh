#!/usr/bin/env bash
# Build a device's images the way Android's build does: install the device
# package into a target-files directory (ROOT, SYSTEM, META, IMAGES) and let
# releasetools (add_img_to_target_files, build_super_image) make the images.
#
# usage: mkimage.sh <device>
#
# The device tree lives in device/<vendor>/<device> (scripts/fetch-device.sh).
# Its device.mk and BoardConfig.mk become misc_info.txt through the misc_info
# rule of Android's core/Makefile (scripts/py/board-misc-info.py); stock
# images named by BOARD_PREBUILT_<PARTITION>IMAGE come from its extract-files.sh.
set -euo pipefail
# Ownership of the installed files only exists inside one fakeroot session.
[ -n "${FAKEROOTKEY:-}" ] || exec fakeroot -- bash "$0" "$@"
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

DEVICE="${1:?usage: mkimage.sh <device>}"
DEV_DIR="$(echo "$PORTS_DIR"/device/*/"$DEVICE")"
OUT="$PORTS_DIR/out/images/$DEVICE-$ARCH"
WORK="$STATE_DIR/image-$DEVICE-$ARCH"
TF="$WORK/target_files"
ROOT="$WORK/rootfs"
IMGTOOLS="$HOST_DIR/lib/imgtools"

[ -f "$DEV_DIR/BoardConfig.mk" ] || {
	echo "no device tree for $DEVICE: run scripts/fetch-device.sh <vendor>/$DEVICE" >&2
	exit 1
}
export PATH="$HOST_BIN:$PATH"

rm -rf "$WORK" "$OUT"
mkdir -p "$ROOT/etc/apk/keys" "$TF"/{META,IMAGES} "$OUT"
cp "$KEYS_DIR"/*.pub "$ROOT/etc/apk/keys/"
python3 -I -B "$SCRIPTS_DIR/py/board-misc-info.py" "$IMGTOOLS/build/core/Makefile" \
	"$PORTS_DIR" "$DEV_DIR" "$WORK/misc_info.txt" "$WORK/board-vars.txt"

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
if grep -qx "init_boot=true" "$WORK/misc_info.txt"; then
	mkdir -p "$TF/INIT_BOOT"
	cp -a "$WORK/RAMDISK" "$TF/INIT_BOOT/RAMDISK"
fi
mkbootfs "$WORK/RAMDISK" | gzip -9n > "$OUT/ramdisk.img"

# misc_info: the device's board config plus host tool locations.
sed -e "/=\$/d" -e "s|=external/avb/|=$IMGTOOLS/avb/|" "$WORK/misc_info.txt" > "$TF/META/misc_info.txt"
cat >> "$TF/META/misc_info.txt" <<EOF
mke2fs_config=$IMGTOOLS/ext4_utils/mke2fs.conf
EOF

# Stock images (BOARD_PREBUILT_<PARTITION>IMAGE) go in as they are.
while IFS== read -r part path; do
	[ -n "$path" ] && [ "$part" != board_info ] || continue
	[ -f "$PORTS_DIR/$path" ] || {
		echo "missing $path: run $DEV_DIR/extract-files.sh <stock firmware>" >&2
		exit 1
	}
	cp --sparse=always "$PORTS_DIR/$path" "$TF/IMAGES/$part.img"
done < "$WORK/board-vars.txt"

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
board_info=$(sed -n 's/^board_info=//p' "$WORK/board-vars.txt")
[ -z "$board_info" ] || cp "$PORTS_DIR/$board_info" "$OUT/android-info.txt"
[ -e "$ROOT/boot/kernel" ] && cp "$ROOT/boot/kernel" "$ROOT/boot/cmdline" "$OUT/"
echo ">>> $OUT:"
ls "$OUT"
