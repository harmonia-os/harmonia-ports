#!/usr/bin/env bash
set -euo pipefail
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

DEVICE="${DEVICE:-qemu}"
IMG="$PORTS_DIR/out/images/$DEVICE-$ARCH"
CMDLINE="$(cat "$IMG/cmdline")"
accel=(-cpu max)
[ -w /dev/kvm ] && accel=(-enable-kvm -cpu host)

common=("${accel[@]}" -m 1024 -smp 2 -nographic -no-reboot
	-kernel "$IMG/kernel" -initrd "$IMG/ramdisk.img"
	-drive "file=$IMG/disk.img,if=none,id=disk0,format=raw,snapshot=on"
	-device virtio-blk-pci,drive=disk0,addr=0x8
	-device virtio-serial-pci -nic none)

if [ "${1:-}" = "--smoketest" ]; then
	log="$STATE_DIR/qemu-$DEVICE-hvc0.log"
	klog="$STATE_DIR/qemu-$DEVICE-kmsg.log"
	rm -f "$log" "$klog"
	timeout -s KILL "${TIMEOUT:-60}" qemu-system-x86_64 "${common[@]}" -monitor none \
		-serial "file:$klog" -chardev "file,id=con0,path=$log" -device virtconsole,chardev=con0 \
		-append "$CMDLINE androidboot.harmonia.smoketest=1 loglevel=8 printk.devkmsg=on earlyprintk=ttyS0,115200,keep console=ttyS0" >/dev/null 2>&1 || true
	cat "$log"
	grep -q "\[SMOKETEST\] PASS" "$log"
	exit
fi

exec qemu-system-x86_64 "${common[@]}" -serial none -monitor none \
	-chardev stdio,id=con0,mux=on,signal=off -device virtconsole,chardev=con0 -append "$CMDLINE"
