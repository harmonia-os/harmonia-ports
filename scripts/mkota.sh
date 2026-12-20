#!/usr/bin/env bash
# Package and sign a flashable Harmonia OS distribution archive (fastboot update zip
# + optional A/B OTA package via ota_from_target_files when delta_generator is installed).
#
# usage: ARCH=aarch64 ./scripts/mkota.sh <device>
set -euo pipefail
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

DEVICE="${1:?usage: mkota.sh <device>}"
OUT="$PORTS_DIR/out/images/$DEVICE-$ARCH"
WORK="$STATE_DIR/image-$DEVICE-$ARCH"
TF="$WORK/target_files"
REL_KEYS="$KEYS_DIR/release"
IMGTOOLS="$HOST_DIR/lib/imgtools"

[ -d "$OUT" ] && [ -f "$OUT/misc_info.txt" ] || {
	echo "no built images in $OUT: run scripts/mkimage.sh $DEVICE first" >&2
	exit 1
}

if [ ! -f "$REL_KEYS/releasekey.pem" ]; then
	"$SCRIPTS_DIR/gen-keys.sh"
fi

FASTBOOT_ZIP="$OUT/harmonia-$DEVICE-$ARCH-fastboot.zip"
rm -f "$FASTBOOT_ZIP" "$FASTBOOT_ZIP.sig" "$FASTBOOT_ZIP.sha256"

echo ">>> building fastboot update zip: $FASTBOOT_ZIP"
(
	cd "$OUT"
	# Include android-info.txt + all partition images (super, vbmeta*, init_boot, boot, vendor_boot, dtbo, etc.)
	files=()
	[ -f android-info.txt ] && files+=(android-info.txt)
	for img in *.img; do
		[ -f "$img" ] || continue
		[ "$img" = "ramdisk.img" ] && continue
		files+=("$img")
	done
	zip -q -0 "$FASTBOOT_ZIP" "${files[@]}"
)

echo ">>> signing $FASTBOOT_ZIP with Harmonia release key"
openssl dgst -sha256 -sign "$REL_KEYS/releasekey.pem" \
	-out "$FASTBOOT_ZIP.sig" "$FASTBOOT_ZIP"
openssl dgst -sha256 -verify <(openssl x509 -in "$REL_KEYS/releasekey.x509.pem" -pubkey -noout) \
	-signature "$FASTBOOT_ZIP.sig" "$FASTBOOT_ZIP"
(
	cd "$OUT"
	sha256sum "$(basename "$FASTBOOT_ZIP")" > "$(basename "$FASTBOOT_ZIP").sha256"
)

# If brillo_update_payload / delta_generator is installed, also build an A/B OTA zip.
if command -v delta_generator >/dev/null 2>&1 && [ -d "$TF/META" ]; then
	OTA_ZIP="$OUT/harmonia-$DEVICE-$ARCH-ota.zip"
	TF_ZIP="$WORK/target_files.zip"
	echo ">>> building A/B OTA zip via ota_from_target_files: $OTA_ZIP"
	(cd "$TF" && zip -q -r "$TF_ZIP" .)
	PYTHONPATH="$IMGTOOLS/releasetools" python3 "$IMGTOOLS/releasetools/ota_from_target_files.py" \
		-k "$REL_KEYS/releasekey" "$TF_ZIP" "$OTA_ZIP"
	rm -f "$TF_ZIP"
fi

echo ">>> distribution artifacts in $OUT:"
ls -lh "$FASTBOOT_ZIP" "$FASTBOOT_ZIP.sig" "$FASTBOOT_ZIP.sha256"
