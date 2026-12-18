#!/usr/bin/env bash
set -euo pipefail

if [ $# -lt 1 ]; then
	echo "usage: $0 host/<recipe>" >&2
	exit 1
fi

PKG_PATH="$1"
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

PKG_DIR="$PORTS_DIR/$PKG_PATH"
[ -f "$PKG_DIR/APKBUILD" ] || { echo "missing $PKG_DIR/APKBUILD" >&2; exit 1; }

mkdir -p "$SRCDEST" "$HOST_BIN" "$HOST_DIR/.installed"
export PATH="$HOST_BIN:$PATH"
export PKG_CONFIG_PATH="$HOST_DIR/lib/pkgconfig:$HOST_DIR/share/pkgconfig"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-0}"
export HOST_DIR HOST_BIN CLANG_DIR SCRIPTS_DIR PY

if [ -x "$CLANG_DIR/bin/clang" ]; then
	export CC="$CLANG_DIR/bin/clang" CXX="$CLANG_DIR/bin/clang++"
	export CXXFLAGS="-stdlib=libc++"
	export LDFLAGS="-fuse-ld=lld -stdlib=libc++ -static-libstdc++ -L$CLANG_DIR/lib/x86_64-unknown-linux-gnu"
fi

host-meson() {
	meson setup --prefix="$HOST_DIR" --libdir=lib --buildtype=release --wrap-mode=nodownload "$@"
}
export -f host-meson

WORKDIR="$STATE_DIR/work-host/${PKG_PATH//\//_}"
export startdir="$PKG_DIR" srcdir="$WORKDIR/src"

. "$PKG_DIR/APKBUILD"
. "$SCRIPTS_DIR/lib/fetch.sh"
export builddir="${builddir:-$srcdir/$pkgname-$pkgver}"

rm -rf "$WORKDIR"
mkdir -p "$srcdir"
fetch_verify_unpack
if declare -f prepare >/dev/null; then (cd "$builddir" && prepare); fi
echo ">>> $pkgname (host): build()"
(cd "$builddir" && build)
echo ">>> $pkgname (host): package()"
(cd "$builddir" && package)
echo "$pkgver" > "$HOST_DIR/.installed/$pkgname"
echo ">>> $pkgname installed into $HOST_DIR"
