#!/usr/bin/env bash
set -euo pipefail
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

DEVICE="${DEVICE:-qemu}"
IMG="$PORTS_DIR/out/images/$DEVICE-$ARCH"
CMDLINE="$(cat "$IMG/cmdline")"
DISK="$STATE_DIR/qemu-$DEVICE-disk.img"
export PATH="$HOST_BIN:$PATH"

# Lay system.img and userdata.img out on one GPT disk, named like the
# partitions of a real device so first-stage init finds them by name.
rm -f "$DISK"
raw=()
for p in system userdata; do
	simg2img "$IMG/$p.img" "$STATE_DIR/qemu-$p.raw" 2>/dev/null || cp "$IMG/$p.img" "$STATE_DIR/qemu-$p.raw"
	raw+=("$STATE_DIR/qemu-$p.raw")
done
mb() { echo $(( ($(stat -c %s "$1") + 1048575) / 1048576 )); }
truncate -s $(( $(mb "${raw[0]}") + $(mb "${raw[1]}") + 4 ))M "$DISK"
sgdisk -o -a 2048 -n "1:2048:+$(mb "${raw[0]}")M" -c 1:system -n 2:0:0 -c 2:userdata "$DISK" >/dev/null
for i in 1 2; do
	start=$(sgdisk -i "$i" "$DISK" | sed -n 's/^First sector: \([0-9]*\).*/\1/p')
	dd if="${raw[$((i - 1))]}" of="$DISK" bs=512 seek="$start" conv=notrunc,sparse status=none
done
rm -f "${raw[@]}"
accel=(-cpu max)
[ -w /dev/kvm ] && accel=(-enable-kvm -cpu host)

common=("${accel[@]}" -m 1024 -smp 2 -nographic -no-reboot
	-kernel "$IMG/kernel" -initrd "$IMG/ramdisk.img"
	-drive "file=$DISK,if=none,id=disk0,format=raw"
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
