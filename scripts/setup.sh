#!/usr/bin/env bash
set -euo pipefail

SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

for tool in clang meson ninja pkgconf expat wayland-scanner apk-tools gperf cmake glib-tools rust libbase aidl hidl-gen protoc; do
	want="$(sed -n "s/^pkgver=//p" "$PORTS_DIR/host/$tool/APKBUILD")"
	if [ "$(cat "$HOST_DIR/.installed/$tool" 2>/dev/null)" != "$want" ]; then
		"$SCRIPTS_DIR/build-host-pkg.sh" "host/$tool"
	fi
done

mkdir -p "$TOOLBIN" "$SYSROOT"

wrapper() {
	local name="$1" driver="$2" extra="$3"
	cat > "$TOOLBIN/$TRIPLE-$name.new" <<WRAP
#!/usr/bin/env bash
link=1
for a in "\$@"; do
	case "\$a" in
		-c|-E|-S|-M|-MM|--version|-v|-print-*|--print-*) link=0; break ;;
	esac
done
if [ "\$link" = 1 ]; then
	exec "$CLANG_DIR/bin/$driver" --target=$TRIPLE$API_LEVEL --sysroot="$SYSROOT" $extra \\
		-fuse-ld=lld -rtlib=compiler-rt -unwindlib=libunwind \\
		-L"$SYSROOT/usr/lib" -Wl,-rpath-link,"$SYSROOT/usr/lib" \\
		-Wl,--dynamic-linker=/system/bin/linker64 "\$@"
fi
exec "$CLANG_DIR/bin/$driver" --target=$TRIPLE$API_LEVEL --sysroot="$SYSROOT" "\$@"
WRAP
	chmod +x "$TOOLBIN/$TRIPLE-$name.new"
	mv "$TOOLBIN/$TRIPLE-$name.new" "$TOOLBIN/$TRIPLE-$name"
}
wrapper clang clang ""
wrapper clang++ clang++ "-stdlib=libc++"
ln -sf "$TRIPLE-clang" "$TOOLBIN/$TRIPLE-cc"
ln -sf "$TRIPLE-clang++" "$TOOLBIN/$TRIPLE-c++"
for tool in ar ranlib strip nm objcopy objdump readelf size strings; do
	ln -sf "$CLANG_DIR/bin/llvm-$tool" "$TOOLBIN/$TRIPLE-$tool"
done
ln -sf "$CLANG_DIR/bin/ld.lld" "$TOOLBIN/$TRIPLE-ld"

cat > "$TOOLBIN/$TRIPLE-pkg-config" <<WRAP
#!/usr/bin/env bash
export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"
export PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig"
export PKG_CONFIG_PATH=""
exec "$HOST_BIN/pkgconf" "\$@"
WRAP
chmod +x "$TOOLBIN/$TRIPLE-pkg-config"

cat > "$MESON_CROSS_FILE" <<INI
[binaries]
c = '$TOOLBIN/$TRIPLE-clang'
cpp = '$TOOLBIN/$TRIPLE-clang++'
ar = '$TOOLBIN/$TRIPLE-ar'
strip = '$TOOLBIN/$TRIPLE-strip'
nm = '$TOOLBIN/$TRIPLE-nm'
objcopy = '$TOOLBIN/$TRIPLE-objcopy'
pkg-config = '$TOOLBIN/$TRIPLE-pkg-config'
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
cpu_family = '$ARCH'
cpu = '$ARCH'
endian = 'little'
INI
