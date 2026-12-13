#!/usr/bin/env bash
# Build a firmware image: ./build.sh [pi4|pi5]
set -euo pipefail

# rpi-image-gen release, pinned by commit so that builds do not change by themselves
RIG_URL=https://github.com/raspberrypi/rpi-image-gen.git
RIG_TAG=v2.10.0
RIG_COMMIT=465677024ad3396144819fdb81646cce882af14f

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA="$DIR/data"
RIG="$DATA/rpi-image-gen"
WORK="$DATA/work"
SSH_KEY="$DATA/id_ed25519"
BOARD="${1:-pi4}"

step() { printf '\n==> %s\n' "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

[[ -f "$DIR/config/firmware-$BOARD.yaml" ]] || die "unknown board '$BOARD' (use pi4 or pi5)"
for tool in git ssh-keygen python3 mmdebstrap podman newuidmap; do
	command -v "$tool" >/dev/null || die "$tool not found, see Requirements in README.md"
done

mkdir -p "$WORK"
if [[ ! -d "$RIG" ]]; then
	step "Downloading rpi-image-gen $RIG_TAG"
	git -c advice.detachedHead=false clone -q --depth 1 --branch "$RIG_TAG" "$RIG_URL" "$RIG"
fi
[[ "$(git -C "$RIG" rev-parse HEAD)" == "$RIG_COMMIT" ]] ||
	die "$RIG is not at $RIG_TAG ($RIG_COMMIT); move it away and run again"

if [[ ! -f "$SSH_KEY" ]]; then
	step "Generating SSH key pair"
	ssh-keygen -q -t ed25519 -N '' -C firmware-dev -f "$SSH_KEY"
fi

step "Building firmware-$BOARD"
"$RIG/rpi-image-gen" build -S "$DIR" -B "$WORK" -c "firmware-$BOARD.yaml" -- \
	IGconf_ssh_pubkey_user1="$SSH_KEY.pub"

# The output directory name contains the git revision; give the image a fixed name
built="$(ls -td "$WORK/image-firmware-$BOARD-"*/ | head -1)firmware-$BOARD.img"
cp --sparse=always "$built" "$DATA/firmware-$BOARD.img"
step "Done: $DATA/firmware-$BOARD.img"
