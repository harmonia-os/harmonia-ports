#!/usr/bin/env bash
# Build a device's images the way Android's build does: install the device
# package into a target-files directory (ROOT, SYSTEM, META, IMAGES) and let
# releasetools (add_img_to_target_files, build_super_image) make the images.
#
# usage: mkimage.sh <device>
#
# device/<vendor>/<device>   the device tree (scripts/fetch-device.sh)
#   misc_info.txt            board configuration, in releasetools' format
#   android-info.txt         optional board info, copied next to the images
# vendor/<vendor>/<device>   stock files, from the tree's extract-files.py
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

VENDOR_DIR="$PORTS_DIR/vendor/${DEV_DIR#"$PORTS_DIR"/device/}"
[ -f "$DEV_DIR/misc_info.txt" ] || {
	echo "no device tree for $DEVICE: run scripts/fetch-device.sh <vendor>/$DEVICE" >&2
	exit 1
}

# The board config: the misc_info.txt of each tree in harmonia.dependencies
# (a common tree's, like BoardConfigCommon.mk), then the device's own; a later
# key wins, as releasetools reads them.
board_trees() {
	local dir="$1" dep
	if [ -f "$dir/harmonia.dependencies" ]; then
		for dep in $(python3 -I -c 'import json,sys
for d in json.load(open(sys.argv[1])): print(d["target_path"])' "$dir/harmonia.dependencies"); do
			case "$dep" in device/*) board_trees "$PORTS_DIR/$dep" ;; esac
		done
	fi
	echo "$dir"
}
MISC_INFO="$(for t in $(board_trees "$DEV_DIR"); do
	[ ! -f "$t/misc_info.txt" ] || cat "$t/misc_info.txt"
done)"
misc() { echo "$MISC_INFO" | sed -n "s/^$1=//p" | tail -1; }
export PATH="$HOST_BIN:$PATH"

rm -rf "$WORK" "$OUT"
mkdir -p "$ROOT/etc/apk/keys" "$TF"/{META,IMAGES} "$OUT"
cp "$KEYS_DIR"/*.pub "$ROOT/etc/apk/keys/"

echo ">>> installing device-$DEVICE"
"$HOST_DIR/usr/sbin/apk" --root "$ROOT" --arch "$ARCH" --keys-dir "$KEYS_DIR" \
	--repository "$PORTS_DIR/out/packages" --initdb --no-scripts --no-cache \
	add "device-$DEVICE"
rm -rf "$ROOT/var/cache/apk"

# Split the rootfs into target-files ROOT/, SYSTEM/ and the other partitions
# the board builds, keeping ownership in fs_config files as Android's
# fs_config tool would write them.
PARTS="system"
for p in system_ext product vendor odm; do
	[ "$(misc building_${p}_image)" != true ] || { PARTS="$PARTS $p"; mkdir -p "$ROOT/$p"; }
done
# Merge optional vendor VINTF manifest fragments into /vendor/etc/vintf/manifest.xml
if [ -d "$ROOT/vendor/etc/vintf/manifest.d" ] && [ -f "$ROOT/vendor/etc/vintf/manifest.xml" ]; then
	python3 - "$ROOT/vendor/etc/vintf/manifest.xml" "$ROOT/vendor/etc/vintf/manifest.d" <<'PYEOF'
import sys, xml.etree.ElementTree as ET
from pathlib import Path
base = Path(sys.argv[1])
frag_dir = Path(sys.argv[2])
tree = ET.parse(base)
root = tree.getroot()
for frag in sorted(frag_dir.glob("*.xml")):
    ft = ET.parse(frag).getroot()
    for child in list(ft):
        root.append(child)
tree.write(base, encoding="utf-8", xml_declaration=True)
PYEOF
fi
bash -euo pipefail -c '
root="$1" tf="$2"; shift 2
cd "$root"
skip=(); for p; do skip+=(! -path "./$p" ! -path "./$p/*"); done
find . "${skip[@]}" -printf "%P %U %G %#m\n" | sort > "$tf/META/root_filesystem_config.txt"
for p; do
	# As fs_config -R "<p>/" writes them: system keeps its prefix, the
	# other partitions are relative to their root.
	if [ "$p" = system ]; then
		find system -printf "%p %U %G %#m\n" | sort > "$tf/META/filesystem_config.txt"
	else
		{ printf " 0 0 0755\n"; find "$p" -printf "%p %U %G %#m\n" | sort; } > "$tf/META/${p}_filesystem_config.txt"
	fi
	mkdir -p "$tf/${p^^}"
	cp -a "$p/." "$tf/${p^^}/"
done
mkdir -p "$tf/ROOT"
tar -C . "${@/#/--exclude=./}" -cf - . | tar -C "$tf/ROOT" -xf -
' _ "$ROOT" "$TF" $PARTS

# The first-stage ramdisk: init, the device fstab and its first-stage modules.
r="$WORK/RAMDISK"
mkdir -p "$r"/{dev,proc,sys,mnt,debug_ramdisk,second_stage_resources,metadata,system,lib/modules}
cp "$ROOT/init" "$r/init"
cp "$ROOT"/vendor/etc/fstab.* "$r/" 2>/dev/null || true
cp "$ROOT"/vendor/lib/modules/* "$r/lib/modules/" 2>/dev/null || true
# Both go in as Make lays them out; misc_info.txt (init_boot, no_boot,
# mkbootimg_args...) decides which images releasetools builds from them.
mkdir -p "$TF/INIT_BOOT" "$TF/BOOT"
cp -a "$WORK/RAMDISK" "$TF/INIT_BOOT/RAMDISK"
cp -a "$WORK/RAMDISK" "$TF/BOOT/RAMDISK"
# The device's kernel, cmdline, dtb, base and pagesize, if it ships them.
[ ! -d "$ROOT/boot" ] || cp -a "$ROOT/boot/." "$TF/BOOT/"
mkbootfs "$WORK/RAMDISK" | gzip -9n > "$OUT/ramdisk.img"

# misc_info: the device's board config plus host tool locations.
echo "$MISC_INFO" | sed "s|=external/avb/|=$IMGTOOLS/avb/|" > "$TF/META/misc_info.txt"
# Prefer real Harmonia AVB release keys over AOSP test keys when generated.
if [ -f "$KEYS_DIR/release/avb_rsa4096.pem" ]; then
	echo ">>> using Harmonia AVB release keys ($KEYS_DIR/release)"
	sed -i \
		-e "s|^avb_vbmeta_key_path=.*|avb_vbmeta_key_path=$KEYS_DIR/release/avb_rsa4096.pem|" \
		-e "s|^avb_vbmeta_system_key_path=.*|avb_vbmeta_system_key_path=$KEYS_DIR/release/avb_system_rsa4096.pem|" \
		"$TF/META/misc_info.txt"
fi
cat >> "$TF/META/misc_info.txt" <<EOF
mke2fs_config=$IMGTOOLS/ext4_utils/mke2fs.conf
EOF
if ! grep -q '^system_reserved_size=' "$TF/META/misc_info.txt"; then
	echo "system_reserved_size=33554432" >> "$TF/META/misc_info.txt"
fi
if [ "$(misc building_vendor_image)" = true ] && ! grep -q '^vendor_reserved_size=' "$TF/META/misc_info.txt"; then
	echo "vendor_reserved_size=16777216" >> "$TF/META/misc_info.txt"
fi
if [ "$(misc building_odm_image)" = true ] && ! grep -q '^odm_reserved_size=' "$TF/META/misc_info.txt"; then
	echo "odm_reserved_size=4194304" >> "$TF/META/misc_info.txt"
fi

if [ -f "$ROOT/system/etc/selinux/plat_file_contexts" ]; then
	echo ">>> compiling file_contexts.bin"
	FC_SRC="$WORK/merged_file_contexts"
	cat "$ROOT/system/etc/selinux/plat_file_contexts" > "$FC_SRC"
	for extra_fc in \
		"$ROOT/vendor/etc/selinux/vendor_file_contexts" \
		"$ROOT/odm/etc/selinux/odm_file_contexts"; do
		if [ -f "$extra_fc" ]; then
			printf '\n' >> "$FC_SRC"
			cat "$extra_fc" >> "$FC_SRC"
		fi
	done
	"$HOST_BIN/sefcontext_compile" -o "$TF/META/file_contexts.bin" "$FC_SRC"
	echo "selinux_fc=$TF/META/file_contexts.bin" >> "$TF/META/misc_info.txt"
	for p in $PARTS; do
		echo "${p}_selinux_fc=$TF/META/file_contexts.bin" >> "$TF/META/misc_info.txt"
	done
fi

# Stock images from proprietary-firmware.txt go in as they are,
# unless that partition is being built from packages (building_<p>_image=true).
if [ -f "$DEV_DIR/proprietary-firmware.txt" ]; then
	for img in $(sed -e 's/#.*//' -e 's/;.*//' -e '/^[[:space:]]*$/d' "$DEV_DIR/proprietary-firmware.txt"); do
		part_name="${img%.img}"
		if [ "$(misc building_${part_name}_image)" = true ]; then
			continue
		fi
		if [ ! -f "$VENDOR_DIR/radio/$img" ]; then
			case "$part_name" in
				boot|dtbo|vendor_boot|system_dlkm|vendor_dlkm|odm_dlkm)
					echo "missing $img: run $DEV_DIR/extract-files.py <stock firmware>" >&2
					exit 1
					;;
				*)
					echo "note: skipping optional firmware $img (not yet extracted)" >&2
					continue
					;;
			esac
		fi
		cp --sparse=always "$VENDOR_DIR/radio/$img" "$TF/IMAGES/$img"
	done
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
[ ! -f "$DEV_DIR/android-info.txt" ] || cp "$DEV_DIR/android-info.txt" "$OUT/"
[ -e "$ROOT/boot/kernel" ] && cp "$ROOT/boot/kernel" "$ROOT/boot/cmdline" "$OUT/"
echo ">>> $OUT:"
ls "$OUT"
