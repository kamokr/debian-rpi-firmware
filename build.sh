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
UPDATE_KEY="$DATA/update.key.pem"     # private, signs updates
UPDATE_CERT="$DATA/update.cert.pem"   # goes into the image
BOARD="${1:-pi4}"

step() { printf '\n==> %s\n' "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

[[ -f "$DIR/config/firmware-$BOARD.yaml" ]] || die "unknown board '$BOARD' (use pi4 or pi5)"
for tool in git ssh-keygen openssl python3 mmdebstrap podman newuidmap rauc mksquashfs; do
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

# Development key for signing updates. Devices only accept updates signed with it.
# The start date is in the past because the Pi has no clock while it is offline.
if [[ ! -f "$UPDATE_KEY" ]]; then
	step "Generating update signing key"
	(umask 077; openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$UPDATE_KEY")
	openssl req -x509 -key "$UPDATE_KEY" -out "$UPDATE_CERT" -subj "/CN=firmware development" \
		-not_before 20250101000000Z -not_after 20450101000000Z
fi

VERSION="$(< "$DIR/VERSION")"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must look like 1.2.3"
VERSION+="+$(git -C "$DIR" describe --always --dirty --exclude='*')"

step "Building firmware-$BOARD $VERSION"
"$RIG/rpi-image-gen" build -S "$DIR" -B "$WORK" -c "firmware-$BOARD.yaml" -- \
	IGconf_ssh_pubkey_user1="$SSH_KEY.pub" \
	IGconf_fwupdate_keyring="$UPDATE_CERT" \
	IGconf_artefact_version="$VERSION"

# The output directory name contains the version; give the results fixed names
built="$WORK/image-firmware-$BOARD-$VERSION"
cp --sparse=always "$built/firmware-$BOARD.img" "$DATA/firmware-$BOARD.img"

# The boot filesystem comes last: without it an interrupted update cannot start
step "Signing the update"
bundle="$(mktemp -d -p "$WORK")"
trap 'rm -rf "$bundle"' EXIT
ln "$built/system.erofs" "$bundle/system.img"
ln "$built/boot.vfat" "$bundle/boot.img"
cat > "$bundle/manifest.raucm" <<EOF
[update]
compatible=firmware-$BOARD
version=$VERSION

[bundle]
format=verity

[image.system]
filename=system.img

[image.boot]
filename=boot.img
EOF
rm -f "$DATA/firmware-$BOARD.raucb"
rauc bundle --cert="$UPDATE_CERT" --key="$UPDATE_KEY" --keyring="$UPDATE_CERT" \
	"$bundle" "$DATA/firmware-$BOARD.raucb"

step "Done: $DATA/firmware-$BOARD.img (SD card), $DATA/firmware-$BOARD.raucb (update)"
