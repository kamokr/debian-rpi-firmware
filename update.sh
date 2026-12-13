#!/usr/bin/env bash
# Install data/firmware-<board>.img on a running device, for development:
#   ./update.sh <address> [pi4|pi5]
# Writes the system to the slot that is not in use and starts it for a trial. The
# device keeps it if its health check passes, and otherwise returns to the old one.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADDRESS="${1:?usage: $0 <address> [pi4|pi5]}"
IMAGE="$DIR/data/firmware-${2:-pi4}.img"

step() { printf '==> %s\n' "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }
# Every freshly written card has a new host key, so the key is not checked
remote() {
	ssh -i "$DIR/data/id_ed25519" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
		-o LogLevel=ERROR -o ConnectTimeout=5 -o ServerAliveInterval=5 "admin@$ADDRESS" "$@"
}
dt() { remote "od -An -v -tx1 /proc/device-tree/chosen/bootloader/$1 | tr -d ' \n'"; }
offset() { echo $(( $(partx -g -o START -n "$1" "$IMAGE") * 512 )); }
part() { tail -c "+$(($1 + 1))" "$IMAGE" | head -c "$2" || true; }   # offset, size

[[ -f "$IMAGE" ]] || die "$IMAGE not found, run ./build.sh first"
board=$(remote '. /etc/os-release; echo "$IMAGE_ID"')
[[ "$board" == "firmware-${2:-pi4}" ]] || die "$ADDRESS runs '$board', not firmware-${2:-pi4}"
old=$((0x$(dt partition)))
[[ $old == "$(remote "sed -n '/^boot_partition=/{s///p;q}' /bootfs/autoboot.txt")" ]] ||
	die "the running slot is not confirmed yet"

boot_at=$(offset 2) boot_size=$(partx -b -g -o SIZE -n 2 "$IMAGE" | tr -d ' ')
# The partition is larger than the erofs filesystem in it; its header has the size
system_at=$(offset 4)
read -r bits < <(od -An -tu1 -j $((system_at + 1024 + 12)) -N1 "$IMAGE")
read -r blocks < <(od -An -tu4 -j $((system_at + 1024 + 36)) -N4 "$IMAGE")
system_size=$((blocks << bits))

write() {   # boot|system, offset, size
	local hash
	step "Writing $1 ($(($3 >> 20)) MB)"
	hash=$(part "$2" "$3" | sha256sum | cut -d' ' -f1)
	part "$2" "$3" | remote "sudo dd of=/dev/disk/by-slot/other/$1 bs=1M iflag=fullblock conv=fsync status=none"
	[[ "$(remote "echo 3 | sudo tee /proc/sys/vm/drop_caches >/dev/null
		sudo head -c $3 /dev/disk/by-slot/other/$1 | sha256sum | cut -d' ' -f1")" == "$hash" ]] ||
		die "$1 was not written correctly"
}

# Without a boot filesystem the slot cannot start. It is written last, so an
# interrupted update never leaves a slot that looks complete.
remote 'sudo dd if=/dev/zero of=/dev/disk/by-slot/other/boot bs=1M count=1 conv=fsync status=none'
write system "$system_at" "$system_size"
write boot "$boot_at" "$boot_size"
[[ -z "${WRITE_ONLY:-}" ]] || { step "Written, not started"; exit 0; }

step "Restarting into the new system"
boot_id=$(remote 'cat /proc/sys/kernel/random/boot_id')
remote 'sudo systemctl reboot --reboot-argument="0 tryboot"' || true
for ((end = SECONDS + 480; SECONDS < end;)); do
	sleep 3
	now=$(remote 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null) && [[ "$now" != "$boot_id" ]] || continue
	if [[ $((0x$(dt partition))) == "$old" ]]; then
		die "the new system failed, the device is back on the old one"
	elif remote 'sudo firmware-slot status' 2>/dev/null | grep -q 'trial: *no'; then
		step "Done, the new system is now the default"
		exit 0
	fi
done
die "no result after 8 minutes"
