#!/usr/bin/env bash
# Clone a device tree into device/<vendor>/<device>, like a local manifest
# entry for LineageOS's device/<vendor>/<device>.
#
# usage: fetch-device.sh <vendor>/<device> [branch]
set -euo pipefail
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

DEV="${1:?usage: fetch-device.sh <vendor>/<device> [branch]}"
BRANCH="${2:-main}"
ORG="${HARMONIA_GITHUB:-https://github.com/harmonia-os}"
DEST="$PORTS_DIR/device/$DEV"

if [ -d "$DEST/.git" ]; then
	git -C "$DEST" pull --ff-only
else
	git clone -b "$BRANCH" "$ORG/device_${DEV//\//_}.git" "$DEST"
fi
