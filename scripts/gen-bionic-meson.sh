#!/bin/sh
# Regenerate system/bionic/bionic-$ARCH.meson from an Android tree (maintainer tool).
set -eu
TOP="${1:?usage: gen-bionic-meson.sh ANDROID_TREE [x86_64|arm64]}"
ARCH="${2:-x86_64}"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/../system/bionic/bionic-$( [ "$ARCH" = arm64 ] && echo aarch64 || echo "$ARCH").meson"
B=""
for f in build/soong/Android.bp bionic/libc/Android.bp bionic/libm/Android.bp \
	bionic/libdl/Android.bp bionic/linker/Android.bp bionic/libc/async_safe/Android.bp \
	bionic/libc/system_properties/Android.bp bionic/libc/tools/Android.bp \
	bionic/tools/Android.bp external/scudo/Android.bp external/gwp_asan/Android.bp \
	external/arm-optimized-routines/Android.bp external/llvm-libc/Android.bp \
	build/make/tools/fs_config/Android.bp system/core/libcutils/Android.bp \
	system/core/property_service/libpropertyinfoparser/Android.bp system/logging/liblog/Android.bp external/google-highway/Android.bp; do
	B="$B --bp $f"
done
cd "$TOP"
python3 -I "$HERE/bp-to-meson.py" --top . --arch "$ARCH" $B \
	--flag platform_sdk_version=36 \
	--external libicu4x_bionic --external libbionic_panic_abort --external liblibc_alloc_rust \
	--object crtbegin_so --object crtend_so --object crtbegin_dynamic \
	--object crtbegin_static --object crtend_android \
	--shared ld-android --shared libdl --shared libdl_android \
	--shared libc --shared libm > "$OUT"
echo "wrote $OUT"
