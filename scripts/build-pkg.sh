#!/usr/bin/env bash
set -euo pipefail

REPACK=0
if [ "${1:-}" = "--repack" ]; then
	REPACK=1
	shift
fi
if [ $# -lt 1 ]; then
	echo "usage: $0 [--repack] <repo/pkg>" >&2
	exit 1
fi

PKG_PATH="$1"
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

PKG_DIR="$PORTS_DIR/$PKG_PATH"
[ -f "$PKG_DIR/APKBUILD" ] || { echo "missing $PKG_DIR/APKBUILD" >&2; exit 1; }

"$SCRIPTS_DIR/setup.sh"
HOST_APK="$HOST_DIR/usr/sbin/apk"
PRIVKEY="$KEYS_DIR/harmonia-local.rsa"
PUBKEY="$KEYS_DIR/harmonia-local.rsa.pub"

mkdir -p "$SRCDEST" "$PKGDEST" "$KEYS_DIR" "$SYSROOT"

if [ -z "${SOURCE_DATE_EPOCH:-}" ]; then
	SOURCE_DATE_EPOCH="$(git -C "$PKG_DIR" log -1 --format=%ct -- . 2>/dev/null || true)"
	SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-0}"
fi
export SOURCE_DATE_EPOCH

if [ ! -f "$PRIVKEY" ] || [ ! -f "$PUBKEY" ]; then
	openssl genrsa -out "$PRIVKEY" 4096 2>/dev/null
	chmod 0600 "$PRIVKEY"
	openssl rsa -in "$PRIVKEY" -pubout -out "$PUBKEY" 2>/dev/null
fi

export CARCH="$ARCH" CHOST="$TRIPLE" CTARGET="$TRIPLE"
export CBUILD="$(uname -m)-pc-linux-gnu"
export PATH="$TOOLBIN:$HOST_BIN:$PATH"
export CC="$TRIPLE-clang" CXX="$TRIPLE-clang++" AR="$TRIPLE-ar" RANLIB="$TRIPLE-ranlib"
export STRIP="$TRIPLE-strip" NM="$TRIPLE-nm" OBJCOPY="$TRIPLE-objcopy" READELF="$TRIPLE-readelf"
export LD="$TRIPLE-ld" PKG_CONFIG="$TRIPLE-pkg-config"
export CFLAGS="${CFLAGS:--O2 -fPIC}" CXXFLAGS="${CXXFLAGS:--O2 -fPIC}" LDFLAGS="${LDFLAGS:-}"
export PKG_CONFIG_SYSROOT_DIR="$SYSROOT" PKG_CONFIG_PATH=""
export PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig"
export SYSROOT HARMONIA_SYSROOT="$SYSROOT" MESON_CROSS_FILE SCRIPTS_DIR PY
export ANDROID_MESON_CROSS="$SCRIPTS_DIR/meson/android-platform-$ARCH.ini"

abuild-meson() {
	meson setup --cross-file "$MESON_CROSS_FILE" --wrap-mode=nodownload \
		--prefix=/usr --libdir=lib --libexecdir=libexec --sysconfdir=/etc \
		--localstatedir=/var --buildtype=plain "$@"
}
android-meson() {
	abuild-meson --cross-file "$ANDROID_MESON_CROSS" "$@"
}
export -f abuild-meson android-meson

WORKDIR="$BUILD_ROOT/work-$ARCH/${PKG_PATH//\//_}"
export startdir="$PKG_DIR" srcdir="$WORKDIR/src" pkgdir="$WORKDIR/pkg"

. "$PKG_DIR/APKBUILD"
. "$SCRIPTS_DIR/lib/fetch.sh"
export builddir="${builddir:-$srcdir/$pkgname-$pkgver}"

default_prepare() {
	local entry fname
	for entry in $source; do
		fname="${entry##*/}"
		case "$fname" in
			*.patch) patch ${patch_args:--p1} -N -i "$srcdir/$fname" ;;
		esac
	done
}

if [ "$REPACK" = "0" ] || [ ! -d "$pkgdir" ]; then
	rm -rf "$WORKDIR"
	mkdir -p "$srcdir" "$pkgdir"
	fetch_verify_unpack
	echo ">>> $pkgname: prepare()"
	if declare -f prepare >/dev/null; then
		(cd "$builddir" && prepare)
	else
		(cd "$builddir" && default_prepare)
	fi
	if declare -f build >/dev/null; then
		echo ">>> $pkgname: build()"
		(cd "$builddir" && build)
	fi
	echo ">>> $pkgname: package()"
	(cd "$builddir" && package)
	case " ${options:-} " in
		*" !strip "*) ;;
		*)
			find "$pkgdir" -type f ! -name "*.a" ! -name "*.o" | while read -r f; do
				if [ "$(head -c 4 "$f" 2>/dev/null || true)" = $'\x7fELF' ]; then
					"$STRIP" --strip-unneeded "$f" 2>/dev/null || true
				fi
			done
			;;
	esac
	for d in usr/include usr/lib usr/share/pkgconfig usr/share/wayland \
		usr/share/wayland-protocols usr/share/hwdata usr/share/X11 usr/share/aclocal; do
		if [ -d "$pkgdir/$d" ]; then
			mkdir -p "$SYSROOT/$d"
			cp -a "$pkgdir/$d/." "$SYSROOT/$d/"
		fi
	done
fi

sign_tar_gz() {
	local sig_dir="$WORKDIR/sigtmp" sig_name=".SIGN.RSA256.$(basename "$PUBKEY")"
	rm -rf "$sig_dir"
	mkdir -p "$sig_dir"
	openssl dgst -sha256 -sign "$PRIVKEY" -out "$sig_dir/$sig_name" "$1"
	tar -C "$sig_dir" --format=ustar --numeric-owner --owner=0 --group=0 \
		--mtime=@"$SOURCE_DATE_EPOCH" -cf "$sig_dir/sig.tar" "$sig_name"
	$PY "$SCRIPTS_DIR/py/tar-cut-eof.py" "$sig_dir/sig.tar"
	gzip -9n -c "$sig_dir/sig.tar" > "$2"
}

STAGE="$WORKDIR/apkbuild"
rm -rf "$STAGE"
mkdir -p "$STAGE/ctrl"
$PY "$SCRIPTS_DIR/py/apk-data-tar.py" "$pkgdir" "$STAGE/data.tar" "$SOURCE_DATE_EPOCH"
gzip -9n -c "$STAGE/data.tar" > "$STAGE/data.tar.gz"

{
	echo "pkgname = $pkgname"
	echo "pkgver = $pkgver-r$pkgrel"
	echo "pkgdesc = ${pkgdesc:-$pkgname}"
	echo "url = ${url:-https://github.com/harmonia-os}"
	echo "builddate = $SOURCE_DATE_EPOCH"
	echo "packager = Harmonia OS <dev@harmonia-os>"
	echo "size = $(du -sb "$pkgdir" | awk '{print $1}')"
	echo "arch = $ARCH"
	echo "origin = $pkgname"
	echo "license = ${license:-MIT}"
	for dep in ${depends:-}; do echo "depend = $dep"; done
	for prov in ${provides:-}; do echo "provides = $prov"; done
	echo "datahash = $(sha256sum "$STAGE/data.tar.gz" | awk '{print $1}')"
} > "$STAGE/ctrl/.PKGINFO"
tar -C "$STAGE/ctrl" --format=ustar --numeric-owner --owner=0 --group=0 \
	--mtime=@"$SOURCE_DATE_EPOCH" -cf "$STAGE/control.tar" .PKGINFO
$PY "$SCRIPTS_DIR/py/tar-cut-eof.py" "$STAGE/control.tar"
gzip -9n -c "$STAGE/control.tar" > "$STAGE/control.tar.gz"
sign_tar_gz "$STAGE/control.tar.gz" "$STAGE/sig.tar.gz"

OUT_APK="$PKGDEST/$pkgname-$pkgver-r$pkgrel.apk"
cat "$STAGE/sig.tar.gz" "$STAGE/control.tar.gz" "$STAGE/data.tar.gz" > "$OUT_APK"
"$HOST_APK" verify --keys-dir "$KEYS_DIR" "$OUT_APK"
echo ">>> built $OUT_APK ($(du -h "$OUT_APK" | awk '{print $1}'))"

"$HOST_APK" index --keys-dir "$KEYS_DIR" -d "Harmonia OS ($ARCH)" \
	-o "$WORKDIR/APKINDEX.unsigned.tar.gz" "$PKGDEST"/*.apk
sign_tar_gz "$WORKDIR/APKINDEX.unsigned.tar.gz" "$WORKDIR/APKINDEX.sig.tar.gz"
cat "$WORKDIR/APKINDEX.sig.tar.gz" "$WORKDIR/APKINDEX.unsigned.tar.gz" > "$PKGDEST/APKINDEX.tar.gz"
