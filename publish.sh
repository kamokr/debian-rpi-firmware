#!/usr/bin/env bash
# Prepare the newest updates for the update server: ./publish.sh <config>|all
# The result is in build/publish/. It is not uploaded.
set -euo pipefail
USAGE="usage: $0 <config>|all"

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$DIR/lib/common.sh"
[[ $# -eq 1 ]] || need_config ""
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
step "Ready in $BUILD/publish. Upload the version directories first and the files \"latest\" last."
