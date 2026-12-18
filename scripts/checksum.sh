#!/usr/bin/env bash
set -euo pipefail

PKG_PATH="${1:?usage: checksum.sh <repo/pkg>}"
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

PKG_DIR="$PORTS_DIR/$PKG_PATH"
case "$PKG_PATH" in
	host/*) srcdir="$STATE_DIR/work-host/${PKG_PATH//\//_}/src" ;;
	*) srcdir="$BUILD_ROOT/work-$ARCH/${PKG_PATH//\//_}/src" ;;
esac
export srcdir startdir="$PKG_DIR"
. "$PKG_DIR/APKBUILD"
[ -n "$source" ] || exit 0

sums=""
for entry in $source; do
	if [[ "$entry" == *"::"* ]]; then
		fname="${entry%%::*}"
	else
		fname="${entry##*/}"
	fi
	if [ -f "$PKG_DIR/$fname" ]; then
		f="$PKG_DIR/$fname"
	elif [ -f "$srcdir/$fname" ]; then
		f="$srcdir/$fname"
	else
		echo "missing $fname: build $PKG_PATH first" >&2
		exit 1
	fi
	sums+="$(sha512sum "$f" | awk '{print $1}')  $fname"$'\n'
done

tmp="$(mktemp)"
awk '/^sha512sums="/{skip=1} !skip{print} skip&&/^"$/{skip=0}' "$PKG_DIR/APKBUILD" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' > "$tmp"
printf '\nsha512sums="\n%s"\n' "$sums" >> "$tmp"
mv "$tmp" "$PKG_DIR/APKBUILD"
