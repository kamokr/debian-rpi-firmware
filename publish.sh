#!/usr/bin/env bash
# Put the newest updates on the update server: ./publish.sh <config>|all [prepare]
#   prepare   only collect the files in build/publish/, do not upload them
# Devices install what is published here during the next night.
set -euo pipefail
USAGE="usage: $0 <config>|all [prepare]"

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$DIR/lib/common.sh"
[[ $# -eq 1 || "${2:-}" == prepare && $# -eq 2 ]] || need_config ""
if [[ "$1" == all ]]; then
	mapfile -t configs < <(list_configs)
else
	need_config "$1"
	configs=("$1")
fi

# Add a file to the server directory: publish <kind> <file>
publish() {
	local version
	version="$(basename "$(dirname "$2")")"
	mkdir -p "$OUT/$version"
	ln -f "$2" "$OUT/$version/"
	echo "$1 $version" >> "$OUT/latest"
}

for CONFIG in "${configs[@]}"; do
	OUT="$BUILD/publish/$CONFIG"
	system="$(newest "$CONFIG" raucb)"
	rm -rf "$OUT"
	mkdir -p "$OUT"
	publish system "$system"
	if has_containers "$CONFIG"; then
		app="$(newest "$CONFIG" app)"
		publish containers "$app"
		cp -rl "$(dirname "$app")/containers" "$OUT/$(basename "$(dirname "$app")")/"
	fi
	step "$CONFIG"
	cat "$OUT/latest"
done
if [[ "${2:-}" == prepare ]]; then
	step "Ready in $BUILD/publish"
	exit 0
fi

[[ -s "$DIR/config/publish-target" ]] ||
	die "write the upload address to config/publish-target, like user@host:/directory"
target="$(< "$DIR/config/publish-target")"

# One SSH connection for everything, so that a password is asked for only once
SSH_DIR="$(mktemp -d)"
trap 'rm -rf "$SSH_DIR"' EXIT
export RSYNC_RSH="ssh -o ControlMaster=auto -o ControlPath=$SSH_DIR/%C -o ControlPersist=30"

cd "$BUILD/publish"
for CONFIG in "${configs[@]}"; do
	server="$(settings "$CONFIG" | sed -n 's/^IGconf_fwupdate_server="\(.*\)"$/\1/p')"
	step "Uploading $CONFIG to $target"
	# "latest" goes last: devices must not look for files that are not there yet
	options=(--recursive --times --relative --chmod=D755,F644)
	rsync "${options[@]}" --info=progress2 --exclude=latest "$CONFIG" "$target/"
	rsync "${options[@]}" --ignore-times "$CONFIG/latest" "$target/"

	# Look at the result like a device does. RAUC needs range requests.
	url="$server/$CONFIG"
	curl -fsS -m 30 "$url/latest" | cmp -s - "$CONFIG/latest" || die "$url/latest is not what was uploaded"
	bundle="$(cd "$CONFIG" && echo */*.raucb)"
	[[ "$(curl -sS -m 30 -r 0-99 -o /dev/null -w '%{http_code}' "$url/$bundle")" == 206 ]] ||
		die "$url/$bundle cannot be read in parts (range requests)"
	step "Published at $url"
done
