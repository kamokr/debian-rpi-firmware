#!/usr/bin/env bash
# Boot the newest image of a Pi 4 configuration in QEMU:
#   ./run.sh <config> [a|b|try|reset]
#   a, b    slot to boot (default: the one selected in autoboot.txt)
#   try     boot the other slot for a trial, like "firmware-slot try" on a real Pi
#   reset   delete the virtual SD card; the next run starts from the newest image
#
# QEMU does not run the Pi's boot firmware. This script does its part: it loads
# the kernel from the chosen slot and tells Linux which slot that is. After a
# restart inside the guest the same slot starts again, so the switch itself and
# the rollback can only be tested on a real Pi.
set -euo pipefail
USAGE="usage: $0 <config> [a|b|try|reset]"

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$DIR/lib/common.sh"
CONFIG="${1:-}"
need_config "$CONFIG"
DISK="$BUILD/$CONFIG/qemu-disk.img"
SSH_PORT="${SSH_PORT:-2222}"
DISPLAY_MODE="${DISPLAY_MODE:-gtk}"   # DISPLAY_MODE=none runs without a window
CARD_SIZE="${CARD_SIZE:-8G}"          # used when the disk is created; a power of two
EXTRA_DISKS="${EXTRA_DISKS:-}"        # disk image files to attach as USB disks

MODE="${2:-default}"
case "$MODE" in
	a|b|try|default) ;;
	reset) rm -f "$DISK"; exit 0 ;;
	*) die "$USAGE" ;;
esac
[[ "$(settings "$CONFIG")" == *'IGconf_device_layer="rpi4"'* ]] || die "QEMU can only run Pi 4 images"

for tool in qemu-system-aarch64 base64 dtc fdtoverlay partx mcopy mtype; do
	command -v "$tool" >/dev/null || die "$tool not found, see Requirements in README.md"
done

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [[ ! -f "$DISK" ]]; then
	IMAGE="$(newest "$CONFIG" img)"
	step "Creating a $CARD_SIZE disk from $IMAGE"
	cp --sparse=always "$IMAGE" "$DISK.part"
	truncate -s "$CARD_SIZE" "$DISK.part"     # QEMU needs a power-of-two SD card size
	mv "$DISK.part" "$DISK"
fi

# autoboot.txt is on partition 1: first the default slot, then the one to try
OFFSET=$(( $(partx -g -o START -n 1 "$DISK") * 512 ))
read -r DEFAULT_PART TRY_PART < <(mtype -i "$DISK@@$OFFSET" ::autoboot.txt |
	sed -n 's/^boot_partition=//p' | tr '\n' ' '; echo)
TRYBOOT=0
case "$MODE" in
	a) BOOT_PART=2 ;;   # partition numbers of boot_a and boot_b
	b) BOOT_PART=3 ;;
	try) BOOT_PART=$TRY_PART TRYBOOT=1 ;;
	default) BOOT_PART=$DEFAULT_PART ;;
esac

step "Reading kernel from partition $BOOT_PART"
OFFSET=$(( $(partx -g -o START -n "$BOOT_PART" "$DISK") * 512 ))
mcopy -n -i "$DISK@@$OFFSET" ::boot.img "$WORK/boot.img"
mcopy -n -i "$WORK/boot.img" ::kernel8.img ::initramfs8 ::cmdline.txt \
	::bcm2711-rpi-4-b.dtb "$WORK/"

cat > "$WORK/qemu.dts" <<E2
/dts-v1/;
/plugin/;

/ {
	/* Keep the Bluetooth driver away from the UART used as serial console */
	fragment@0 {
		target-path = "/soc/serial@7e201000/bluetooth";
		__overlay__ { status = "disabled"; };
	};

	/* QEMU emulates the DWC2 USB controller, not the Pi 4's PCIe one */
	fragment@1 {
		target-path = "/soc/usb@7e980000";
		__overlay__ { status = "okay"; };
	};

	/* QEMU connects the SD card to the older controller. Number it 0, as on a
	   real Pi, because the image expects its system card at mmcblk0. */
	fragment@2 {
		target-path = "/aliases";
		__overlay__ {
			mmc0 = "/soc/mmcnr@7e300000";
			mmc1 = "/emmc2bus/mmc@7e340000";
		};
	};

	/* What the Pi firmware reports: booted from SD card (1), this partition */
	fragment@3 {
		target-path = "/chosen";
		__overlay__ {
			bootloader {
				boot-mode = <1>;
				partition = <$BOOT_PART>;
				tryboot = <$TRYBOOT>;
			};
		};
	};
};
E2
dtc -q -@ -I dts -O dtb -o "$WORK/qemu.dtbo" "$WORK/qemu.dts"
fdtoverlay -i "$WORK/bcm2711-rpi-4-b.dtb" -o "$WORK/qemu.dtb" "$WORK/qemu.dtbo"

# The Pi firmware replaces serial0 with the real serial port name
CMDLINE="$(tr -d '\n' < "$WORK/cmdline.txt" | sed 's/console=serial0/console=ttyAMA1/')"

# QEMU's network card is usb0, which the image does not configure. Pass its
# settings to systemd on the command line, so the image needs nothing for QEMU.
# The address is fixed: the card gets a random MAC on every boot, so with DHCP it
# would change and the SSH port forward would stop working.
NETWORK="[Match]
Name=usb0
[Network]
Address=10.0.2.15/24
Gateway=10.0.2.2
DNS=10.0.2.3
"
CMDLINE+=" systemd.set_credential_binary=network.network.10-qemu:$(base64 -w0 <<< "$NETWORK")"

# QEMU's watchdog resets the board as soon as it is started
CMDLINE+=" systemd.watchdog_sec=0"

USB_DISKS=()
for file in $EXTRA_DISKS; do
	id="usb${#USB_DISKS[@]}"
	USB_DISKS+=(-drive "file=$file,if=none,id=$id,format=raw" -device "usb-storage,drive=$id")
done

step "Starting QEMU, partition $BOOT_PART (log in with ./ssh.sh)"
# The board always has 2 GB, but without the upper half in the device tree Linux
# sees a little under 1 GB, like the smallest supported device.
qemu-system-aarch64 \
	-machine raspi4b -cpu cortex-a72 -smp 4 -m 2G \
	-accel tcg,thread=multi \
	-kernel "$WORK/kernel8.img" \
	-initrd "$WORK/initramfs8" \
	-dtb "$WORK/qemu.dtb" \
	-append "$CMDLINE" \
	-drive "file=$DISK,if=sd,index=0,format=raw" \
	-usb -device usb-kbd \
	-netdev "user,id=net0,hostfwd=tcp:127.0.0.1:$SSH_PORT-10.0.2.15:22" \
	-device usb-net,netdev=net0 \
	"${USB_DISKS[@]}" \
	-display "$DISPLAY_MODE" \
	-serial mon:stdio
