#!/bin/bash
# Boot a Harmonia image on Cuttlefish, keeping Cuttlefish's own kernel and vendor partitions.
# usage: run-cuttlefish.sh [--smoketest]   (CF_DIR: unpacked aosp_cf_x86_64 artifacts)
set -euo pipefail
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

CF_DIR="${CF_DIR:-$PORTS_DIR/../cuttlefish/cf-base}"
CF_TOOLS="${CF_TOOLS:-/usr/lib/cuttlefish-common/bin}"
IMG="$PORTS_DIR/out/images/cuttlefish-$ARCH"
WORK="$STATE_DIR/cuttlefish"
GROUP=harmonia
TIMEOUT="${TIMEOUT:-120}"

[ -e "$IMG/system.img" ] || { echo "run scripts/mkimage.sh cuttlefish first" >&2; exit 1; }

rm -rf "$WORK"
mkdir -p "$WORK"
for f in "$CF_DIR"/*; do ln -s "$f" "$WORK/"; done
rm "$WORK"/{super,init_boot,vbmeta,vbmeta_system}.img

cp --sparse=always "$CF_DIR/super.img" "$WORK/super.img"
"$CF_TOOLS/lpadd" --replace --readonly "$WORK/super.img" system_a \
	google_system_dynamic_partitions_a "$IMG/system.img"

"$CF_DIR/bin/mkbootimg" --header_version 4 \
	--ramdisk "$IMG/ramdisk.img" --output "$WORK/init_boot.img"
truncate -s "$(stat -c %s "$CF_DIR/init_boot.img")" "$WORK/init_boot.img"

for v in vbmeta vbmeta_system; do
	python3 -s -E -B "$CF_TOOLS/avbtool.py" make_vbmeta_image --flags 2 \
		--padding_size 65536 --output "$WORK/$v.img"
done

cvd rm --group_name="$GROUP" >/dev/null 2>&1 || true
boot_args=()
[ "${1:-}" = --smoketest ] && boot_args=(--extra_bootconfig_args=androidboot.harmonia.smoketest=1)

timeout "$TIMEOUT" cvd create --group_name="$GROUP" --instance_nums=2 \
	--host_path="$CF_DIR" --product_path="$WORK" \
	--memory_mb=2048 --cpus=2 --enable_sandbox=false --start_webrtc=false \
	--daemon=true "${boot_args[@]}" >"$WORK/cvd.log" 2>&1 || true

log=$(cvd fleet 2>/dev/null | python3 -I -B -c '
import json, sys
t = sys.stdin.read(); fleet = json.loads(t[t.index("{"):])
for g in fleet["groups"]:
    if g["group_name"] == sys.argv[1]:
        print(g["instances"][0]["instance_dir"] + "/kernel.log")' "$GROUP")
cp "$log" "$STATE_DIR/cuttlefish-kernel.log"
cvd rm --group_name="$GROUP" >/dev/null 2>&1 || true

if [ "${1:-}" = --smoketest ]; then
	grep -a "SMOKETEST\|  ok \|  FAIL " "$STATE_DIR/cuttlefish-kernel.log" | sed 's/^\[[^]]*\] //'
	grep -aq "\[SMOKETEST\] PASS" "$STATE_DIR/cuttlefish-kernel.log"
fi
