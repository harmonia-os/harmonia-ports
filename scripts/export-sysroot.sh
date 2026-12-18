#!/usr/bin/env bash
# Export a self-contained Bionic sysroot + Clang cross-toolchain from harmonia-os.
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HARMONIA_OS="${HARMONIA_OS:-$(cd "$TOOLS_DIR/../../harmonia-os" && pwd)}"
APORTS_DIR="${APORTS_DIR:-$(cd "$TOOLS_DIR/.." && pwd)}"
ARCH="${ARCH:-x86_64}"
API_LEVEL="${API_LEVEL:-37}"
TRIPLE="${ARCH}-linux-android"
CLANG_DIR="${CLANG_DIR:-$HARMONIA_OS/prebuilts/clang/host/linux-x86/clang-r584948b}"
PRODUCT_OUT="${PRODUCT_OUT:-$HARMONIA_OS/out/target/product/cf_${ARCH}}"

BUILD_DIR="$APORTS_DIR/.build"
SYSROOT="$BUILD_DIR/sysroot-${ARCH}"
TOOLBIN="$BUILD_DIR/toolchain-${ARCH}/bin"

case "$ARCH" in
  x86_64) KERNEL_ASM="asm-x86" ;;
  aarch64) KERNEL_ASM="asm-arm64" ;;
  *) echo "Unsupported ARCH: $ARCH" >&2; exit 1 ;;
esac

echo "Exporting Harmonia Bionic sysroot ($TRIPLE, API $API_LEVEL) -> $SYSROOT"
rm -rf "$SYSROOT" "$TOOLBIN"
mkdir -p "$SYSROOT/usr/include" "$SYSROOT/usr/lib" "$TOOLBIN"

# 1. Bionic libc & kernel UAPI headers
cp -a "$HARMONIA_OS/bionic/libc/include/." "$SYSROOT/usr/include/"
cp -a "$HARMONIA_OS/bionic/libc/kernel/uapi/." "$SYSROOT/usr/include/"
cp -a "$HARMONIA_OS/bionic/libc/kernel/uapi/${KERNEL_ASM}/asm" "$SYSROOT/usr/include/"
cp -a "$HARMONIA_OS/bionic/libc/kernel/android/uapi/." "$SYSROOT/usr/include/"
cp -a "$HARMONIA_OS/bionic/libc/kernel/android/scsi/." "$SYSROOT/usr/include/"

# Remove non-target asm-* dirs from usr/include
rm -rf "$SYSROOT/usr/include/asm-arm" "$SYSROOT/usr/include/asm-arm64" \
       "$SYSROOT/usr/include/asm-riscv" "$SYSROOT/usr/include/asm-x86"

# 2. C++ STL headers (libc++)
mkdir -p "$SYSROOT/usr/include/c++/v1"
cp -a "$CLANG_DIR/include/c++/v1/." "$SYSROOT/usr/include/c++/v1/"
if [ -d "$CLANG_DIR/android_libc++/platform/${ARCH}/include/c++/v1" ]; then
  rm -f "$SYSROOT/usr/include/c++/v1/__config_site"
  cp -a "$CLANG_DIR/android_libc++/platform/${ARCH}/include/c++/v1/." "$SYSROOT/usr/include/c++/v1/"
fi

# 3. Bionic CRT objects
CRT_BASE="$HARMONIA_OS/out/soong/.intermediates/bionic/libc"
cp -a "$CRT_BASE/crtbegin_dynamic/android_${ARCH}/crtbegin_dynamic.o" "$SYSROOT/usr/lib/"
cp -a "$CRT_BASE/crtbegin_so/android_${ARCH}/crtbegin_so.o" "$SYSROOT/usr/lib/"
cp -a "$CRT_BASE/crtend_android/android_${ARCH}/crtend_android.o" "$SYSROOT/usr/lib/"
cp -a "$CRT_BASE/crtend_so/android_${ARCH}/crtend_so.o" "$SYSROOT/usr/lib/"
if [ -f "$CRT_BASE/crtbegin_static/android_${ARCH}/crtbegin_static.o" ]; then
  cp -a "$CRT_BASE/crtbegin_static/android_${ARCH}/crtbegin_static.o" "$SYSROOT/usr/lib/"
fi

# 4. Core Bionic & Android HAL/Binder shared libraries (zlib/openssl come from aports)
cp -a "$PRODUCT_OUT/system/lib64/bootstrap/"*.so "$SYSROOT/usr/lib/"
for lib in libc++.so liblog.so libbase.so libbinder.so libbinder_ndk.so libhidlbase.so libhwbinder.so libhardware.so libvintf.so; do
  if [ -f "$PRODUCT_OUT/system/lib64/$lib" ]; then
    cp -a "$PRODUCT_OUT/system/lib64/$lib" "$SYSROOT/usr/lib/"
  fi
done

# Provide libunwind.a in sysroot/usr/lib for Clang's -unwindlib=libunwind
UNWIND_A="$(find "$CLANG_DIR/lib/clang" -path "*/linux/${ARCH}/libunwind.a" | head -n1)"
if [ -n "$UNWIND_A" ]; then
  cp -a "$UNWIND_A" "$SYSROOT/usr/lib/libunwind.a"
fi

# Bionic provides pthread and rt symbols directly in libc.so; provide empty static
# archives (matching Alpine/musl convention) so -lpthread / -lrt link cleanly without DT_NEEDED.
"$CLANG_DIR/bin/llvm-ar" rcs "$SYSROOT/usr/lib/librt.a"
"$CLANG_DIR/bin/llvm-ar" rcs "$SYSROOT/usr/lib/libpthread.a"

# 5. Cross-compiler wrapper scripts (only pass linker flags when linking, so Meson/CMake -Werror=unused-command-line-argument checks pass)
cat > "$TOOLBIN/${TRIPLE}-clang" <<EOF
#!/usr/bin/env bash
LINK=1
for a in "\$@"; do
  case "\$a" in
    -c|-E|-S|-M|-MM|--version|-v|-print-*|--print-*) LINK=0; break ;;
  esac
done
if [ "\$LINK" = "1" ]; then
  exec "$CLANG_DIR/bin/clang" \\
    --target=${TRIPLE}${API_LEVEL} \\
    --sysroot="$SYSROOT" \\
    -fuse-ld=lld \\
    -rtlib=compiler-rt \\
    -unwindlib=libunwind \\
    -L"$SYSROOT/usr/lib" \\
    -Wl,-rpath-link,"$SYSROOT/usr/lib" \\
    -Wl,--dynamic-linker=/system/bin/linker64 \\
    "\$@"
else
  exec "$CLANG_DIR/bin/clang" \\
    --target=${TRIPLE}${API_LEVEL} \\
    --sysroot="$SYSROOT" \\
    "\$@"
fi
EOF

cat > "$TOOLBIN/${TRIPLE}-clang++" <<EOF
#!/usr/bin/env bash
LINK=1
for a in "\$@"; do
  case "\$a" in
    -c|-E|-S|-M|-MM|--version|-v|-print-*|--print-*) LINK=0; break ;;
  esac
done
if [ "\$LINK" = "1" ]; then
  exec "$CLANG_DIR/bin/clang++" \\
    --target=${TRIPLE}${API_LEVEL} \\
    --sysroot="$SYSROOT" \\
    -stdlib=libc++ \\
    -isystem "$SYSROOT/usr/include/c++/v1" \\
    -fuse-ld=lld \\
    -rtlib=compiler-rt \\
    -unwindlib=libunwind \\
    -L"$SYSROOT/usr/lib" \\
    -Wl,-rpath-link,"$SYSROOT/usr/lib" \\
    -Wl,--dynamic-linker=/system/bin/linker64 \\
    "\$@"
else
  exec "$CLANG_DIR/bin/clang++" \\
    --target=${TRIPLE}${API_LEVEL} \\
    --sysroot="$SYSROOT" \\
    -stdlib=libc++ \\
    -isystem "$SYSROOT/usr/include/c++/v1" \\
    "\$@"
fi
EOF

chmod +x "$TOOLBIN/${TRIPLE}-clang" "$TOOLBIN/${TRIPLE}-clang++"
ln -sf "${TRIPLE}-clang" "$TOOLBIN/${TRIPLE}-cc"
ln -sf "${TRIPLE}-clang++" "$TOOLBIN/${TRIPLE}-c++"
for tool in ar ranlib strip nm objcopy objdump readelf size strings; do
  ln -sf "$CLANG_DIR/bin/llvm-${tool}" "$TOOLBIN/${TRIPLE}-${tool}"
done
ln -sf "$CLANG_DIR/bin/ld.lld" "$TOOLBIN/${TRIPLE}-ld"

# 7. Smoke test C compilation against our Bionic sysroot
TMP_C="$BUILD_DIR/smoke.c"
TMP_BIN="$BUILD_DIR/smoke"
cat > "$TMP_C" <<'EOF'
#include <stdio.h>
int main(void) { puts("hello from harmonia bionic"); return 0; }
EOF
"$TOOLBIN/${TRIPLE}-clang" -O2 -fPIE -pie "$TMP_C" -o "$TMP_BIN"
file "$TMP_BIN"
readelf -d "$TMP_BIN" | grep NEEDED
rm -f "$TMP_C" "$TMP_BIN"
echo "Sysroot & toolchain ready at: $SYSROOT"
