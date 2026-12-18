PORTS_DIR="$(cd "$SCRIPTS_DIR/.." && pwd)"
STATE_DIR="$PORTS_DIR/.build"
BUILD_ROOT="${HARMONIA_BUILD:-$STATE_DIR}"
SRCDEST="$STATE_DIR/cache/sources"
HOST_DIR="$STATE_DIR/host"
HOST_BIN="$HOST_DIR/bin"
CLANG_DIR="$HOST_DIR/clang"
KEYS_DIR="$STATE_DIR/keys"
ARCH="${ARCH:-x86_64}"
TRIPLE="$ARCH-linux-android"
API_LEVEL=37
SYSROOT="$BUILD_ROOT/sysroot-$ARCH"
TOOLBIN="$BUILD_ROOT/toolchain-$ARCH/bin"
MESON_CROSS_FILE="$BUILD_ROOT/meson-cross-$ARCH.ini"
PKGDEST="$PORTS_DIR/out/packages/$ARCH"
PY="python3 -I -B"

case "$ARCH" in
	x86_64|aarch64) ;;
	*) echo "unsupported ARCH: $ARCH" >&2; exit 1 ;;
esac
