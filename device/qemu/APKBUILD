pkgname=device-qemu
pkgver=0.1
pkgrel=0
pkgdesc="Harmonia OS device tree for QEMU virtual machines"
url="https://github.com/harmonia-os/harmonia-ports"
arch="x86_64"
license="Apache-2.0"
depends="harmonia-base"
options="!check !strip"

_kernel=1d4643962de178ec599d55e8f6e84a058ee5e857
_modules="virtio_pci_modern_dev.ko virtio_pci_legacy_dev.ko virtio_pci.ko virtio_blk.ko virtio_console.ko"
source="
	gki-x86_64-$_kernel.tar::git+https://android.googlesource.com/kernel/prebuilts/6.6/x86-64#commit=$_kernel&path=kernel-6.6,virtio_pci_modern_dev.ko,virtio_pci_legacy_dev.ko,virtio_pci.ko,virtio_blk.ko,virtio_console.ko
	cmdline
	fstab.qemu
	modules.load
	modules.dep
	init.qemu.rc
	ueventd.qemu.rc
	build.prop
	qemu-smoketest
	"
builddir="$srcdir"

package() {
	local k="$srcdir"/gki-x86_64-$_kernel
	install -Dm644 "$k"/kernel-6.6 "$pkgdir"/boot/kernel
	install -Dm644 cmdline "$pkgdir"/boot/cmdline
	for m in $_modules; do
		install -Dm644 "$k"/$m "$pkgdir"/vendor/lib/modules/$m
	done
	install -m644 modules.load modules.dep "$pkgdir"/vendor/lib/modules/
	install -Dm644 fstab.qemu "$pkgdir"/vendor/etc/fstab.qemu
	install -Dm644 init.qemu.rc "$pkgdir"/vendor/etc/init/hw/init.qemu.rc
	install -Dm644 ueventd.qemu.rc "$pkgdir"/vendor/etc/ueventd.rc
	install -Dm644 build.prop "$pkgdir"/vendor/build.prop
	install -Dm755 qemu-smoketest "$pkgdir"/vendor/bin/qemu-smoketest
}

sha512sums="
b200dc2b6549bc6b1464e8d0c4b97eebbc86424e5d82a89166b4f0943d18f3c5bb94739f2025386fc4c82b0e4bc3a0876da8dfa05cb5c7b48cc4d860ba696b1b  gki-x86_64-1d4643962de178ec599d55e8f6e84a058ee5e857.tar
38ac4174fa85664cb77cdb6787dddb50e593de1c25184db30469d9ba75b04d5b83ad2b5c4b24bd5b791f6aff8855eb636ecdc256966aeea14ebe15ff74e073c1  cmdline
e46f56c1df7d9c647088b879bbac143e0060187a3e25151f1a3a28ee3df803a0a0478db9f60aa2a86a3d8d93df397c6c7e3aa5faaba968527fde92d4539416c3  fstab.qemu
1f39b595dce79e812dded2ce29995add215fea296b79c8c903286165b96b73f9d2a20b2fbd0ddee764453fae7b06c64f4a186ab34601394dcbe73c30396ef735  modules.load
7adc5fa61747fa2b22b3fa7f6d82e54bea689e8af88d308a62ff31b513c4b85fe57c14c07e1c1224dbad17d0a0911c50f0042d786ea63382a0f3e0fab8210910  modules.dep
4a31d6ac20758334b55789a4ab7fe1312bffe2d3df9ebe8f6abbfb02aab213909b6a606dfc36e7b8994249c6071e1aea473e614aedc50c656a293e0bd149330d  init.qemu.rc
4abe0e38297dc1d0efc8d8b73e64d3a3e57eab63aa195e6b69f7b5edb05694c218e5d30f3c8f244b99e0d186ea2d1aa9ead5bbb6502042cfc5bf8a17abce7f0a  ueventd.qemu.rc
3988558526dad773f5e6b67079c2acde3a45bd8c917b9db68c0ee6729a2f55f2b4108a6c4930d7c5bd4df982fbc5f20b038164284d3a63c747472a7153b1d377  build.prop
913849acc5feea45f9ba60d9aa6a92c3d744a51271ed314712dfdc9cfacd6104263e6ee333f0e568b9d1d1f3bcf5a2814aea67a8a08c0d9832fe1318d7494c14  qemu-smoketest
"
