#!/usr/bin/env bash
# Bootstrap self-contained host build tools (ninja, meson, pkgconf) in harmonia-ports/.build/host/
# and generate the Meson cross-compilation file for the target Bionic sysroot.
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HARMONIA_OS="${HARMONIA_OS:-$(cd "$TOOLS_DIR/../../harmonia-os" && pwd)}"
APORTS_DIR="${APORTS_DIR:-$(cd "$TOOLS_DIR/.." && pwd)}"
ARCH="${ARCH:-x86_64}"
TRIPLE="${ARCH}-linux-android"
BUILD_ROOT="$APORTS_DIR/.build"
SYSROOT="$BUILD_ROOT/sysroot-${ARCH}"
TOOLBIN="$BUILD_ROOT/toolchain-${ARCH}/bin"
SRCDEST="$APORTS_DIR/src-cache"
HOST_DIR="$BUILD_ROOT/host"
HOST_BIN="$HOST_DIR/bin"
MESON_VER="1.12.1"
PKGCONF_VER="2.3.0"
EXPAT_VER="2.11.0"
WAYLAND_VER="1.26.0"

mkdir -p "$SRCDEST" "$HOST_BIN"

# 1. Host ninja from AOSP prebuilt build-tools
NINJA_PREBUILT="$HARMONIA_OS/prebuilts/build-tools/linux-x86/bin/ninja"
if [ ! -x "$NINJA_PREBUILT" ]; then
  echo "Missing AOSP prebuilt ninja: $NINJA_PREBUILT" >&2
  exit 1
fi
ln -sf "$NINJA_PREBUILT" "$HOST_BIN/ninja"

# 2. Host meson (pure Python)
if [ ! -x "$HOST_BIN/meson" ]; then
  MESON_TAR="$SRCDEST/meson-${MESON_VER}.tar.gz"
  if [ ! -f "$MESON_TAR" ]; then
    echo ">>> Fetching meson-${MESON_VER}..."
    curl -fSL "https://github.com/mesonbuild/meson/releases/download/${MESON_VER}/meson-${MESON_VER}.tar.gz" \
      -o "$MESON_TAR.tmp"
    mv "$MESON_TAR.tmp" "$MESON_TAR"
  fi
  rm -rf "$HOST_DIR/meson-${MESON_VER}"
  tar -xzf "$MESON_TAR" -C "$HOST_DIR"
  cat > "$HOST_BIN/meson" <<EOF
#!/usr/bin/env bash
exec python3 "$HOST_DIR/meson-${MESON_VER}/meson.py" "\$@"
EOF
  chmod +x "$HOST_BIN/meson"
fi

# 3. Host pkgconf (provides pkg-config)
if [ ! -x "$HOST_BIN/pkg-config" ]; then
  PKGCONF_TAR="$SRCDEST/pkgconf-${PKGCONF_VER}.tar.xz"
  if [ ! -f "$PKGCONF_TAR" ]; then
    echo ">>> Fetching pkgconf-${PKGCONF_VER}..."
    curl -fSL "https://distfiles.ariadne.space/pkgconf/pkgconf-${PKGCONF_VER}.tar.xz" \
      -o "$PKGCONF_TAR.tmp"
    mv "$PKGCONF_TAR.tmp" "$PKGCONF_TAR"
  fi
  PKGCONF_WORK="$BUILD_ROOT/host-pkgconf-src"
  rm -rf "$PKGCONF_WORK"
  mkdir -p "$PKGCONF_WORK"
  tar -xJf "$PKGCONF_TAR" -C "$PKGCONF_WORK"
  (
    cd "$PKGCONF_WORK/pkgconf-${PKGCONF_VER}"
    ./configure --prefix="$HOST_DIR" --disable-shared --enable-static
    make -j"$(nproc)"
    make install
  )
  cat > "$HOST_BIN/pkg-config" <<EOF
#!/usr/bin/env bash
unset PKG_CONFIG_SYSROOT_DIR
export PKG_CONFIG_LIBDIR="$HOST_DIR/lib/pkgconfig:$HOST_DIR/share/pkgconfig"
export PKG_CONFIG_PATH=""
# The host prefix is pkgconf's own default prefix; keep its -I/-L flags.
export PKG_CONFIG_ALLOW_SYSTEM_CFLAGS=1 PKG_CONFIG_ALLOW_SYSTEM_LIBS=1
exec "$HOST_BIN/pkgconf" "\$@"
EOF
  chmod +x "$HOST_BIN/pkg-config"
fi

# 3b. Host wayland-scanner (needed to cross-compile wayland & Wayland compositors)
if [ ! -x "$HOST_BIN/wayland-scanner" ]; then
  EXPAT_TAR="$SRCDEST/expat-${EXPAT_VER}.tar.xz"
  if [ ! -f "$EXPAT_TAR" ]; then
    curl -fSL "https://github.com/libexpat/libexpat/releases/download/R_${EXPAT_VER//./_}/expat-${EXPAT_VER}.tar.xz" \
      -o "$EXPAT_TAR.tmp"
    mv "$EXPAT_TAR.tmp" "$EXPAT_TAR"
  fi
  WAYLAND_TAR="$SRCDEST/wayland-${WAYLAND_VER}.tar.xz"
  if [ ! -f "$WAYLAND_TAR" ]; then
    curl -fSL "https://gitlab.freedesktop.org/wayland/wayland/-/releases/${WAYLAND_VER}/downloads/wayland-${WAYLAND_VER}.tar.xz" \
      -o "$WAYLAND_TAR.tmp"
    mv "$WAYLAND_TAR.tmp" "$WAYLAND_TAR"
  fi
  if [ ! -f "$HOST_DIR/lib/pkgconfig/expat.pc" ]; then
    EXPAT_WORK="$BUILD_ROOT/host-expat-src"
    rm -rf "$EXPAT_WORK"
    mkdir -p "$EXPAT_WORK"
    tar -xJf "$EXPAT_TAR" -C "$EXPAT_WORK"
    (
      cd "$EXPAT_WORK/expat-${EXPAT_VER}"
      ./configure --prefix="$HOST_DIR" --disable-shared --enable-static --without-docbook --without-examples --without-tests
      make -j"$(nproc)"
      make install
    )
  fi
  WL_WORK="$BUILD_ROOT/host-wayland-src"
  rm -rf "$WL_WORK"
  mkdir -p "$WL_WORK"
  tar -xJf "$WAYLAND_TAR" -C "$WL_WORK"
  (
    export PATH="$HOST_BIN:$PATH"
    export PKG_CONFIG_LIBDIR="$HOST_DIR/lib/pkgconfig"
    export PKG_CONFIG_PATH=""
    cd "$WL_WORK/wayland-${WAYLAND_VER}"
    "$HOST_BIN/meson" setup build \
      --prefix="$HOST_DIR" \
      --libdir=lib \
      -Dlibraries=false \
      -Dscanner=true \
      -Ddocumentation=false \
      -Dtests=false \
      -Ddtd_validation=false
    "$HOST_BIN/meson" compile -C build
    "$HOST_BIN/meson" install -C build
  )
fi

# 4. Target sysroot-isolated pkg-config wrapper in TOOLBIN
if [ -d "$TOOLBIN" ]; then
  cat > "$TOOLBIN/${TRIPLE}-pkg-config" <<EOF
#!/usr/bin/env bash
export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"
export PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig"
export PKG_CONFIG_PATH=""
exec "$HOST_BIN/pkgconf" "\$@"
EOF
  chmod +x "$TOOLBIN/${TRIPLE}-pkg-config"
fi

# 5. Generate Meson cross-file for target Bionic architecture
case "$ARCH" in
  x86_64)  CPU_FAMILY="x86_64";  CPU="x86_64" ;;
  aarch64) CPU_FAMILY="aarch64"; CPU="aarch64" ;;
  *) echo "Unsupported ARCH: $ARCH" >&2; exit 1 ;;
esac

CROSS_FILE="$BUILD_ROOT/meson-cross-${ARCH}.ini"
cat > "$CROSS_FILE" <<EOF
[binaries]
c = '$TOOLBIN/${TRIPLE}-clang'
cpp = '$TOOLBIN/${TRIPLE}-clang++'
ar = '$TOOLBIN/${TRIPLE}-ar'
strip = '$TOOLBIN/${TRIPLE}-strip'
nm = '$TOOLBIN/${TRIPLE}-nm'
pkg-config = '$TOOLBIN/${TRIPLE}-pkg-config'
pkgconfig = '$TOOLBIN/${TRIPLE}-pkg-config'
wayland-scanner = '$HOST_BIN/wayland-scanner'

[built-in options]
c_args = ['-O2', '-fPIC']
cpp_args = ['-O2', '-fPIC']

[properties]
sys_root = '$SYSROOT'
pkg_config_libdir = '$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig'
needs_exe_wrapper = true

[host_machine]
system = 'linux'
cpu_family = '$CPU_FAMILY'
cpu = '$CPU'
endian = 'little'
EOF

echo "Host tools ready:"
echo "  ninja:      $("$HOST_BIN/ninja" --version)"
echo "  meson:      $("$HOST_BIN/meson" --version)"
echo "  pkg-config: $("$HOST_BIN/pkg-config" --version)"
echo "  cross-file: $CROSS_FILE"
