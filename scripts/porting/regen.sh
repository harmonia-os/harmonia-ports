#!/bin/sh
set -eu
PORT="${1:?usage: regen.sh <repo/pkg> [ANDROID_TREE]}"
HERE="$(cd "$(dirname "$0")" && pwd)"
PORTS="$(cd "$HERE/../.." && pwd)"
TOP="$(cd "${2:-$PORTS/../harmonia-os}" && pwd)"
ARGS="$PORTS/$PORT/gen.args"
NAME="$(basename "$PORT")"
cd "$TOP"
if grep -qx -- --host "$ARGS"; then
	python3 -I -B "$HERE/bp-to-meson.py" --top . $(cat "$ARGS") > "$PORTS/$PORT/$NAME.meson"
	echo "wrote $PORT/$NAME.meson"
	exit 0
fi
for arch in x86_64 aarch64; do
	case "$arch" in aarch64) bparch=arm64 ;; *) bparch="$arch" ;; esac
	python3 -I -B "$HERE/bp-to-meson.py" --top . --arch "$bparch" $(cat "$ARGS") > "$PORTS/$PORT/$NAME-$arch.meson"
	echo "wrote $PORT/$NAME-$arch.meson"
done
