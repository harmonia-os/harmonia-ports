#!/usr/bin/env bash
# Take a device's stock images (vendor, odm, boot, ...) from its stock firmware,
# like LineageOS extract-files takes its blobs. The list comes from
# device/<device>/prebuilt-images.txt.
#
# usage: extract-images.sh <device> <stock dir containing *.img or super.img>
set -euo pipefail
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

DEVICE="${1:?usage: extract-images.sh <device> <stock dir>}"
STOCK="$(cd "${2:?usage: extract-images.sh <device> <stock dir>}" && pwd)"
LIST="$PORTS_DIR/device/$DEVICE/prebuilt-images.txt"
DEST="$STATE_DIR/prebuilt-images/$DEVICE"
SLOT="${SLOT:-a}"
export PATH="$HOST_BIN:$PATH"

rm -rf "$DEST"
mkdir -p "$DEST"
super=""
while read -r img; do
	[ -n "$img" ] || continue
	if [ -f "$STOCK/$img.img" ]; then
		cp --sparse=always "$STOCK/$img.img" "$DEST/$img.img"
		continue
	fi
	[ -f "$STOCK/super.img" ] || { echo "$img.img not found in $STOCK" >&2; exit 1; }
	if [ -z "$super" ]; then
		super="$DEST/.super"
		mkdir -p "$super"
		lpunpack --slot=0 "$STOCK/super.img" "$super"
	fi
	if [ -f "$super/${img}_$SLOT.img" ]; then
		mv "$super/${img}_$SLOT.img" "$DEST/$img.img"
	elif [ -f "$super/$img.img" ]; then
		mv "$super/$img.img" "$DEST/$img.img"
	else
		echo "$img not found in $STOCK/super.img" >&2
		exit 1
	fi
done < "$LIST"
rm -rf "$DEST/.super"
ls -la "$DEST"
