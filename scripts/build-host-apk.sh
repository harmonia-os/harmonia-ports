#!/usr/bin/env bash
# Build a native host `apk` binary (from harmonia-ports/src-cache/apk-tools-v*.tar.gz)
# used locally to generate APKINDEX.tar.gz and populate rootfs trees from .apk packages.
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APORTS_DIR="${APORTS_DIR:-$(cd "$TOOLS_DIR/.." && pwd)}"
HOST_DIR="$APORTS_DIR/.build/host"
HOST_APK="$HOST_DIR/usr/sbin/apk"
APK_VER="2.14.14"
TARBALL="$APORTS_DIR/src-cache/apk-tools-v${APK_VER}.tar.gz"

if [ -x "$HOST_APK" ]; then
  echo "$HOST_APK"
  exit 0
fi

if [ ! -f "$TARBALL" ]; then
  mkdir -p "$(dirname "$TARBALL")"
  curl -fSL "https://gitlab.alpinelinux.org/alpine/apk-tools/-/archive/v${APK_VER}/apk-tools-v${APK_VER}.tar.gz" \
    -o "$TARBALL.tmp"
  mv "$TARBALL.tmp" "$TARBALL"
fi

WORKDIR="$APORTS_DIR/.build/host-apk-src"
rm -rf "$WORKDIR" "$HOST_DIR"
mkdir -p "$WORKDIR" "$HOST_DIR"
tar -xzf "$TARBALL" -C "$WORKDIR"

make -C "$WORKDIR/apk-tools-v${APK_VER}" -j"$(nproc)" \
  LUA=no \
  PKG_CONFIG=true \
  SBINDIR=/usr/sbin \
  LIBDIR=/usr/lib \
  OPENSSL_CFLAGS="" \
  OPENSSL_LIBS="-lssl -lcrypto" \
  ZLIB_CFLAGS="" \
  ZLIB_LIBS="-lz" \
  LDFLAGS="-Wl,-rpath,$HOST_DIR/usr/lib" \
  compile

make -C "$WORKDIR/apk-tools-v${APK_VER}" \
  LUA=no \
  PKG_CONFIG=true \
  scdocs-y="" \
  SBINDIR=/usr/sbin \
  LIBDIR=/usr/lib \
  OPENSSL_CFLAGS="" \
  OPENSSL_LIBS="-lssl -lcrypto" \
  ZLIB_CFLAGS="" \
  ZLIB_LIBS="-lz" \
  LDFLAGS="-Wl,-rpath,$HOST_DIR/usr/lib" \
  DESTDIR="$HOST_DIR" \
  install

"$HOST_APK" --version
echo "$HOST_APK"
