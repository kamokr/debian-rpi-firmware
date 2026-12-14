#!/usr/bin/env bash
# Install the newest build on a running device over SSH:
#   ./update.sh <address> <config> [system|containers]
# Without the last argument it installs both, each from its newest build. The device
# starts a new system for a trial, keeps it if its health check passes, and
# otherwise returns to the old one.
set -euo pipefail
USAGE="usage: $0 <address> <config> [system|containers]"

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$DIR/lib/common.sh"
ADDRESS="${1:?$USAGE}"
CONFIG="${2:-}"
need_config "$CONFIG"
WHAT="${3:-all}"
[[ "$WHAT" =~ ^(all|system|containers)$ ]] || die "$USAGE"
REMOTE=/mnt/storage0/firmware/upload

# Every freshly written card has a new host key, so the key is not checked
remote() {
	ssh -i "$KEYS/id_ed25519" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
		-o LogLevel=ERROR -o ConnectTimeout=5 -o ServerAliveInterval=5 "admin@$ADDRESS" "$@"
}
slot() { remote 'sudo firmware-slot status' | sed -n "s/^$1: *//p"; }

# Copy files, named relative to a directory, to the device: upload <directory> <file>...
upload() {
	step "Copying $(basename "$2")"
	tar -C "$1" -cf - "${@:2}" |
		remote "sudo rm -rf $REMOTE && sudo mkdir -p $REMOTE && sudo tar -C $REMOTE --no-same-owner -xf -"
}
install() {   # <command>
	remote "sudo $1; result=\$?; sudo rm -rf $REMOTE; exit \$result"
}

update_system() {
	local bundle old boot_id end now running
	bundle="$(newest "$CONFIG" raucb)"
	old=$(slot running)
	upload "$(dirname "$bundle")" "$(basename "$bundle")"
	install "rauc install $REMOTE/$(basename "$bundle")"

	step "Restarting into the new system"
	boot_id=$(remote 'cat /proc/sys/kernel/random/boot_id')
	remote 'sudo firmware-slot try' || true
	for ((end = SECONDS + 480; SECONDS < end;)); do
		sleep 3
		now=$(remote 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null) && [[ "$now" != "$boot_id" ]] || continue
		running=$(slot running 2>/dev/null) && [[ -n "$running" ]] || continue
		[[ "$running" != "$old" ]] || die "the new system failed, the device is back on the old one"
		if [[ "$(slot trial)" == no ]]; then
			step "Running system $(slot version)"
			return
		fi
	done
	die "no result after 8 minutes"
}

update_containers() {
	local app
	app="$(newest "$CONFIG" app)"
	upload "$(dirname "$app")" "$(basename "$app")" containers
	install "firmware-app install $REMOTE/$(basename "$app")"
}

[[ "$WHAT" == containers ]] || update_system
# "all" also works for a configuration that never had containers
[[ "$WHAT" == system ]] || { [[ "$WHAT" == all ]] && ! compgen -G "$BUILD/$CONFIG/*/*.app" >/dev/null; } ||
	update_containers
