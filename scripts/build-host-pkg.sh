#!/usr/bin/env bash
# Build a host tool recipe (host/<name>/APKBUILD) natively into .build/host.
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: $0 host/<name>" >&2
  exit 1
fi

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APORTS_DIR="${APORTS_DIR:-$(cd "$TOOLS_DIR/.." && pwd)}"
PKG_PATH="$1"
PKG_DIR="$APORTS_DIR/$PKG_PATH"
BUILD_ROOT="$APORTS_DIR/.build"
HOST_DIR="$BUILD_ROOT/host"
SRCDEST="$APORTS_DIR/src-cache"

[ -f "$PKG_DIR/APKBUILD" ] || { echo "Missing APKBUILD: $PKG_DIR/APKBUILD" >&2; exit 1; }
[ -x "$HOST_DIR/bin/meson" ] || "$TOOLS_DIR/build-host-tools.sh"

export PATH="$HOST_DIR/bin:$PATH"
export PKG_CONFIG_PATH="$HOST_DIR/lib/pkgconfig"
# Host tools use the same Clang and a static libc++, as Soong does for host.
HARMONIA_OS="${HARMONIA_OS:-$(cd "$TOOLS_DIR/../../harmonia-os" && pwd)}"
CLANG_DIR="${CLANG_DIR:-$HARMONIA_OS/prebuilts/clang/host/linux-x86/clang-r584948b}"
export CC="$CLANG_DIR/bin/clang" CXX="$CLANG_DIR/bin/clang++"
export CXXFLAGS="-stdlib=libc++"
export LDFLAGS="-fuse-ld=lld -stdlib=libc++ -static-libstdc++ -L$CLANG_DIR/lib/x86_64-unknown-linux-gnu"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-0}"

host-meson() {
  meson setup --prefix="$HOST_DIR" --libdir=lib \
    --buildtype=release --wrap-mode=nodownload "$@"
}
export -f host-meson

WORKDIR="$BUILD_ROOT/work-host/${PKG_PATH//\//_}"
export startdir="$PKG_DIR" srcdir="$WORKDIR/src"

# shellcheck disable=SC1090
source "$PKG_DIR/APKBUILD"
# shellcheck source=functions.sh
source "$TOOLS_DIR/functions.sh"
export builddir="${builddir:-$srcdir/${pkgname}-${pkgver}}"

rm -rf "$WORKDIR"
mkdir -p "$srcdir" "$SRCDEST"
fetch_verify_unpack

if declare -f prepare >/dev/null 2>&1; then (cd "$builddir" && prepare); fi
echo ">>> $pkgname (host): build()"
(cd "$builddir" && build)
echo ">>> $pkgname (host): package()"
(cd "$builddir" && package)
echo ">>> $pkgname installed into $HOST_DIR"
