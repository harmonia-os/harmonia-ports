#!/usr/bin/env bash
# Alpine-style APKBUILD cross-builder targeting Harmonia OS Bionic sysroot.
# Emits signed Alpine v2 .apk packages and updates signed APKINDEX.tar.gz.
set -euo pipefail

REPACK=0
if [ "${1:-}" = "--repack" ]; then
  REPACK=1
  shift
fi

if [ $# -lt 1 ]; then
  echo "Usage: $0 [--repack] <repo/pkg>  (e.g., main/dash)" >&2
  exit 1
fi

PKG_PATH="$1"
TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HARMONIA_OS="${HARMONIA_OS:-$(cd "$TOOLS_DIR/../../harmonia-os" && pwd)}"
APORTS_DIR="${APORTS_DIR:-$(cd "$TOOLS_DIR/.." && pwd)}"
ARCH="${ARCH:-x86_64}"
TRIPLE="${ARCH}-linux-android"
BUILD_ROOT="$APORTS_DIR/.build"
SYSROOT="$BUILD_ROOT/sysroot-${ARCH}"
TOOLBIN="$BUILD_ROOT/toolchain-${ARCH}/bin"
KEYS_DIR="$BUILD_ROOT/keys"
PRIVKEY="$KEYS_DIR/harmonia-local.rsa"
PUBKEY="$KEYS_DIR/harmonia-local.rsa.pub"
SRCDEST="$APORTS_DIR/src-cache"
PKGDEST="$APORTS_DIR/out/packages/${ARCH}"

HOST_BIN="$BUILD_ROOT/host/bin"
MESON_CROSS_FILE="$BUILD_ROOT/meson-cross-${ARCH}.ini"

if [ ! -x "$TOOLBIN/${TRIPLE}-clang" ]; then
  "$TOOLS_DIR/export-sysroot.sh"
fi

if [ ! -x "$HOST_BIN/meson" ] || [ ! -x "$HOST_BIN/pkg-config" ] || [ ! -f "$MESON_CROSS_FILE" ]; then
  "$TOOLS_DIR/build-host-tools.sh"
fi

HOST_APK="$("$TOOLS_DIR/build-host-apk.sh" | tail -n1)"

PKG_DIR="$APORTS_DIR/$PKG_PATH"
if [ ! -f "$PKG_DIR/APKBUILD" ]; then
  echo "Missing APKBUILD: $PKG_DIR/APKBUILD" >&2
  exit 1
fi

mkdir -p "$SRCDEST" "$PKGDEST" "$KEYS_DIR"

# Reproducible packaging: every timestamp in the .apk is the last commit
# touching the port directory (or 0 for an uncommitted port).
if [ -z "${SOURCE_DATE_EPOCH:-}" ]; then
  SOURCE_DATE_EPOCH="$(git -C "$PKG_DIR" log -1 --format=%ct -- . 2>/dev/null || true)"
  SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-0}"
fi
export SOURCE_DATE_EPOCH

# Generate local RSA-4096 signing keypair once (never committed to git)
if [ ! -f "$PRIVKEY" ] || [ ! -f "$PUBKEY" ]; then
  echo ">>> Generating local APK signing keypair in $KEYS_DIR..."
  openssl genrsa -out "$PRIVKEY" 4096 2>/dev/null
  chmod 0600 "$PRIVKEY"
  openssl rsa -in "$PRIVKEY" -pubout -out "$PUBKEY" 2>/dev/null
fi

# Standard Alpine APKBUILD environment
export CHOST="$TRIPLE"
export CBUILD="$(uname -m)-pc-linux-gnu"
export CTARGET="$TRIPLE"
export PATH="$TOOLBIN:$HOST_BIN:$PATH"
export CC="${TRIPLE}-clang"
export CXX="${TRIPLE}-clang++"
export AR="${TRIPLE}-ar"
export RANLIB="${TRIPLE}-ranlib"
export STRIP="${TRIPLE}-strip"
export NM="${TRIPLE}-nm"
export OBJCOPY="${TRIPLE}-objcopy"
export READELF="${TRIPLE}-readelf"
export LD="${TRIPLE}-ld"
export PKG_CONFIG="${TRIPLE}-pkg-config"
export CFLAGS="${CFLAGS:--O2 -fPIC}"
export CXXFLAGS="${CXXFLAGS:--O2 -fPIC}"
export LDFLAGS="${LDFLAGS:-}"
export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"
export PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig"
export PKG_CONFIG_PATH=""
export HARMONIA_SYSROOT="$SYSROOT"
export MESON_CROSS_FILE

abuild-meson() {
  meson setup \
    --cross-file "$MESON_CROSS_FILE" \
    --wrap-mode=nodownload \
    --prefix=/usr \
    --libdir=lib \
    --libexecdir=libexec \
    --sysconfdir=/etc \
    --localstatedir=/var \
    --buildtype=plain \
    "$@"
}
export -f abuild-meson

WORKDIR="$BUILD_ROOT/work-${ARCH}/${PKG_PATH//\//_}"
export startdir="$PKG_DIR"
export srcdir="$WORKDIR/src"
export pkgdir="$WORKDIR/pkg"

# shellcheck disable=SC1090
source "$PKG_DIR/APKBUILD"

export builddir="${builddir:-$srcdir/${pkgname}-${pkgver}}"

if [ "$REPACK" = "0" ] || [ ! -d "$pkgdir" ]; then
  rm -rf "$WORKDIR"
  mkdir -p "$srcdir" "$pkgdir"

  # Fetch sources (supports Alpine filename::url syntax)
  for entry in $source; do
    if [[ "$entry" == *"::"* ]]; then
      fname="${entry%%::*}"
      url="${entry#*::}"
    else
      url="$entry"
      fname="${entry##*/}"
    fi
    if [[ "$url" == git+* ]]; then
      # name.tar::git+URL#commit=SHA[&path=dir1,dir2]
      # Deterministic snapshot: `git archive` of a pinned commit, uncompressed.
      if [ ! -f "$SRCDEST/$fname" ]; then
        frag="${url#*#}"; repo="${url%%#*}"; repo="${repo#git+}"
        commit=$(sed -n 's/.*commit=\([0-9a-f]*\).*/\1/p' <<<"$frag")
        paths=$(sed -n 's/.*path=\([^&]*\).*/\1/p' <<<"$frag" | tr ',' ' ')
        [ -n "$commit" ] || { echo "git source without commit: $entry" >&2; exit 1; }
        gtmp="$WORKDIR.git"
        rm -rf "$gtmp"; git init -q "$gtmp"
        echo "Fetching $repo@$commit..."
        git -C "$gtmp" fetch -q --depth 1 "$repo" "$commit"
        # shellcheck disable=SC2086
        git -C "$gtmp" archive --format=tar --prefix="${fname%.tar}/" "$commit" $paths > "$SRCDEST/$fname.tmp"
        rm -rf "$gtmp"
        mv "$SRCDEST/$fname.tmp" "$SRCDEST/$fname"
      fi
      ln -sf "$SRCDEST/$fname" "$srcdir/$fname"
    elif [[ "$url" == http://* || "$url" == https://* ]]; then
      if [ ! -f "$SRCDEST/$fname" ]; then
        echo "Fetching $url..."
        curl -fSL "$url" -o "$SRCDEST/$fname.tmp"
        mv "$SRCDEST/$fname.tmp" "$SRCDEST/$fname"
      fi
      ln -sf "$SRCDEST/$fname" "$srcdir/$fname"
    else
      cp -a "$PKG_DIR/$entry" "$srcdir/"
    fi
  done

  # Verify sha512sums (Alpine abuild style)
  if [ -n "${sha512sums:-}" ]; then
    echo ">>> $pkgname: checking sha512sums"
    (cd "$srcdir" && printf '%s\n' "$sha512sums" | sed '/^[[:space:]]*$/d' | sha512sum -c -)
  fi

  # Unpack source archives
  for entry in $source; do
    fname="${entry%%::*}"
    fname="${fname##*/}"
    case "$fname" in
      *.tar.gz|*.tgz) tar -xzf "$srcdir/$fname" -C "$srcdir" ;;
      *.tar.xz) tar -xJf "$srcdir/$fname" -C "$srcdir" ;;
      *.tar.bz2) tar -xjf "$srcdir/$fname" -C "$srcdir" ;;
      *.tar) tar -xf "$srcdir/$fname" -C "$srcdir" ;;
    esac
  done

  default_prepare() {
    local p_args="${patch_args:--p1}"
    for entry in $source; do
      local fname="${entry##*/}"
      case "$fname" in
        *.patch)
          echo ">>> $pkgname: applying $fname"
          patch $p_args -N -i "$srcdir/$fname"
          ;;
        *.patch.gz)
          echo ">>> $pkgname: applying $fname"
          gzip -dc "$srcdir/$fname" | patch $p_args -N
          ;;
        *.patch.xz)
          echo ">>> $pkgname: applying $fname"
          xz -dc "$srcdir/$fname" | patch $p_args -N
          ;;
      esac
    done
  }

  if declare -f prepare >/dev/null 2>&1; then
    echo ">>> $pkgname: prepare()"
    (cd "$builddir" && prepare)
  else
    echo ">>> $pkgname: default_prepare()"
    (cd "$builddir" && default_prepare)
  fi

  echo ">>> $pkgname: build()"
  (cd "$builddir" && build)

  echo ">>> $pkgname: package()"
  (cd "$builddir" && package)

  # Strip ELF binaries & libraries in pkgdir
  find "$pkgdir" -type f ! -name "*.a" ! -name "*.o" | while read -r f; do
    if [ "$(head -c 4 "$f" 2>/dev/null || true)" = $'\x7fELF' ]; then
      "$STRIP" --strip-unneeded "$f" 2>/dev/null || true
    fi
  done

  # Stage headers, libraries & pkgconfig/protocol metadata into Bionic cross-sysroot for downstream ports
  if [ -d "$pkgdir/usr/include" ]; then
    mkdir -p "$SYSROOT/usr/include"
    cp -a "$pkgdir/usr/include/." "$SYSROOT/usr/include/"
  fi
  if [ -d "$pkgdir/usr/lib" ]; then
    mkdir -p "$SYSROOT/usr/lib"
    cp -a "$pkgdir/usr/lib/." "$SYSROOT/usr/lib/"
  fi
  for sdir in pkgconfig wayland wayland-protocols hwdata X11 aclocal; do
    if [ -d "$pkgdir/usr/share/$sdir" ]; then
      mkdir -p "$SYSROOT/usr/share/$sdir"
      cp -a "$pkgdir/usr/share/$sdir/." "$SYSROOT/usr/share/$sdir/"
    fi
  done
fi

# Helper: strip trailing 512-byte zero EOF blocks from a tar archive (abuild-tar --cut equivalent)
cut_tar_eof() {
  python3 - "$1" <<'PY'
import sys
path = sys.argv[1]
data = open(path, 'rb').read()
while len(data) >= 512 and data[-512:] == b'\x00' * 512:
    data = data[:-512]
open(path, 'wb').write(data)
PY
}

# Helper: sign a gzipped tar stream with RSA-SHA256 (.SIGN.RSA256.<pubkey_basename>)
make_sig_tar_gz() {
  local payload_gz="$1"
  local out_sig_gz="$2"
  local sig_dir="$WORKDIR/sigtmp"
  local sig_name=".SIGN.RSA256.$(basename "$PUBKEY")"
  rm -rf "$sig_dir"
  mkdir -p "$sig_dir"
  openssl dgst -sha256 -sign "$PRIVKEY" -out "$sig_dir/$sig_name" "$payload_gz"
  tar -C "$sig_dir" --format=ustar --numeric-owner --owner=0 --group=0 --mtime=@"$SOURCE_DATE_EPOCH" -cf "$sig_dir/sig.tar" "$sig_name"
  cut_tar_eof "$sig_dir/sig.tar"
  gzip -9n -c "$sig_dir/sig.tar" > "$out_sig_gz"
}

# Build real Alpine v2 .apk (3 concatenated gzip streams: signature + control + data)
APK_STAGE="$WORKDIR/apkbuild"
rm -rf "$APK_STAGE"
mkdir -p "$APK_STAGE/ctrl"

# 1. Data stream (PAX format with Alpine APK-TOOLS.checksum.SHA1 per file/symlink)
python3 - "$pkgdir" "$APK_STAGE/data.tar" "$SOURCE_DATE_EPOCH" <<'PY'
import hashlib, os, stat, sys, tarfile

pkgdir, out_tar, epoch = sys.argv[1], sys.argv[2], int(sys.argv[3])
with tarfile.open(out_tar, "w", format=tarfile.PAX_FORMAT) as tf:
    for root, dirs, files in os.walk(pkgdir):
        dirs.sort()
        files.sort()
        rel_root = os.path.relpath(root, pkgdir)
        if rel_root != ".":
            ti = tf.gettarinfo(root, arcname=rel_root)
            ti.mtime = epoch
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = "root"
            tf.addfile(ti)
        for name in files:
            full = os.path.join(root, name)
            rel = name if rel_root == "." else os.path.join(rel_root, name)
            ti = tf.gettarinfo(full, arcname=rel)
            ti.mtime = epoch
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = "root"
            if ti.issym():
                digest = hashlib.sha1(os.readlink(full).encode("utf-8", "surrogateescape")).hexdigest()
                ti.pax_headers = {"APK-TOOLS.checksum.SHA1": digest}
                tf.addfile(ti)
            elif ti.isreg():
                h = hashlib.sha1()
                with open(full, "rb") as f:
                    for chunk in iter(lambda: f.read(65536), b""):
                        h.update(chunk)
                ti.pax_headers = {"APK-TOOLS.checksum.SHA1": h.hexdigest()}
                with open(full, "rb") as f:
                    tf.addfile(ti, f)
            else:
                tf.addfile(ti)
PY
gzip -9n -c "$APK_STAGE/data.tar" > "$APK_STAGE/data.tar.gz"
DATAHASH="$(sha256sum "$APK_STAGE/data.tar.gz" | awk '{print $1}')"
INSTALLED_SIZE="$(du -sb "$pkgdir" | awk '{print $1}')"
BUILDDATE="$SOURCE_DATE_EPOCH"

# 2. Control stream (.PKGINFO)
{
  echo "# Generated by Harmonia OS build-pkg"
  echo "pkgname = $pkgname"
  echo "pkgver = ${pkgver}-r${pkgrel}"
  echo "pkgdesc = ${pkgdesc:-$pkgname}"
  echo "url = ${url:-https://github.com/harmonia-os}"
  echo "builddate = $BUILDDATE"
  echo "packager = Harmonia OS Builder <dev@harmonia-os>"
  echo "size = $INSTALLED_SIZE"
  echo "arch = $ARCH"
  echo "origin = $pkgname"
  echo "license = ${license:-MIT}"
  for dep in ${depends:-}; do
    echo "depend = $dep"
  done
  for prov in ${provides:-}; do
    echo "provides = $prov"
  done
  echo "datahash = $DATAHASH"
} > "$APK_STAGE/ctrl/.PKGINFO"

tar -C "$APK_STAGE/ctrl" --format=ustar --numeric-owner --owner=0 --group=0 --mtime=@"$SOURCE_DATE_EPOCH" -cf "$APK_STAGE/control.tar" .PKGINFO
cut_tar_eof "$APK_STAGE/control.tar"
gzip -9n -c "$APK_STAGE/control.tar" > "$APK_STAGE/control.tar.gz"

# 3. Signature stream over control.tar.gz
make_sig_tar_gz "$APK_STAGE/control.tar.gz" "$APK_STAGE/sig.tar.gz"

# Remove any stale versions of this package before emitting new .apk
rm -f "$PKGDEST/${pkgname}-${pkgver}-r${pkgrel}.tar.gz" "$PKGDEST/${pkgname}-${pkgver}-r${pkgrel}.apk"
OUT_APK="$PKGDEST/${pkgname}-${pkgver}-r${pkgrel}.apk"
cat "$APK_STAGE/sig.tar.gz" "$APK_STAGE/control.tar.gz" "$APK_STAGE/data.tar.gz" > "$OUT_APK"

# Verify signature & archive integrity with host apk
"$HOST_APK" verify --keys-dir "$KEYS_DIR" "$OUT_APK"
echo ">>> Built & verified APK: $OUT_APK ($(du -h "$OUT_APK" | awk '{print $1}'))"

# Rebuild & sign APKINDEX.tar.gz for the repo
INDEX_TMP="$WORKDIR/APKINDEX.unsigned.tar.gz"
INDEX_SIG="$WORKDIR/APKINDEX.sig.tar.gz"
"$HOST_APK" index --keys-dir "$KEYS_DIR" \
  -d "Harmonia OS main ($ARCH)" \
  -o "$INDEX_TMP" \
  "$PKGDEST"/*.apk
make_sig_tar_gz "$INDEX_TMP" "$INDEX_SIG"
cat "$INDEX_SIG" "$INDEX_TMP" > "$PKGDEST/APKINDEX.tar.gz"
echo ">>> Updated signed index: $PKGDEST/APKINDEX.tar.gz"
