#!/usr/bin/env bash
# Install data/firmware-<board>.raucb on a running device over SSH:
#   ./update.sh <address> [pi4|pi5]
# The device starts it for a trial, keeps it if its health check passes, and
# otherwise returns to the old system.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADDRESS="${1:?usage: $0 <address> [pi4|pi5]}"
BUNDLE="$DIR/data/firmware-${2:-pi4}.raucb"
REMOTE=/mnt/storage0/firmware/update.raucb

step() { printf '==> %s\n' "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }
# Every freshly written card has a new host key, so the key is not checked
remote() {
	ssh -i "$DIR/data/id_ed25519" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
		-o LogLevel=ERROR -o ConnectTimeout=5 -o ServerAliveInterval=5 "admin@$ADDRESS" "$@"
}
slot() { remote 'sudo firmware-slot status' | sed -n "s/^$1: *//p"; }

[[ -f "$BUNDLE" ]] || die "$BUNDLE not found, run ./build.sh first"
old=$(slot running)

step "Copying $(du -h "$BUNDLE" | cut -f1)"
remote "sudo mkdir -p ${REMOTE%/*} && sudo tee $REMOTE >/dev/null" < "$BUNDLE"
step "Installing"
remote "sudo rauc install $REMOTE; result=\$?; sudo rm $REMOTE; exit \$result"

step "Restarting into the new system"
boot_id=$(remote 'cat /proc/sys/kernel/random/boot_id')
remote 'sudo firmware-slot try' || true
for ((end = SECONDS + 480; SECONDS < end;)); do
	sleep 3
	now=$(remote 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null) && [[ "$now" != "$boot_id" ]] || continue
	running=$(slot running 2>/dev/null) && [[ -n "$running" ]] || continue
	[[ "$running" != "$old" ]] || die "the new system failed, the device is back on the old one"
	if [[ "$(slot trial)" == no ]]; then
		step "Done, running $(slot version)"
		exit 0
	fi
done
die "no result after 8 minutes"
