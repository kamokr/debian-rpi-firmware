#!/usr/bin/env bash
# Build a firmware image and its updates: ./build.sh <config>|all [containers|clean]
#   containers   build only the update for the containers, which is much faster
#   clean        delete old builds; keeps the newest image, system and containers
# The results are in build/<config>/<version>/.
set -euo pipefail
USAGE="usage: $0 <config>|all [containers|clean]"

# rpi-image-gen release, pinned by commit so that builds do not change by themselves
RIG_URL=https://github.com/raspberrypi/rpi-image-gen.git
RIG_TAG=v2.10.0
RIG_COMMIT=465677024ad3396144819fdb81646cce882af14f

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$DIR/lib/common.sh"
WORK="$BUILD/work"
SSH_KEY="$KEYS/id_ed25519"
UPDATE_KEY="$KEYS/update.key.pem"     # private, signs updates
UPDATE_CERT="$KEYS/update.cert.pem"   # goes into the image

CONFIG="${1:-}"
[[ "$CONFIG" == all ]] || need_config "$CONFIG"
[[ $# -eq 1 || "$*" == "$CONFIG containers" || "$*" == "$CONFIG clean" ]] || die "$USAGE"
if [[ "$CONFIG" == all ]]; then
	[[ -z "${BUILD_NUMBER:-}" ]] || die "BUILD_NUMBER needs a single configuration"
	mapfile -t configs < <(list_configs)
	for CONFIG in "${configs[@]}"; do
		"$DIR/build.sh" "$CONFIG" "${@:2}"
	done
	step "Finished: ${configs[*]}"
	exit 0
fi
COUNTER="$DIR/config/$CONFIG/build-number"
ONLY_CONTAINERS="${2:-}"
for tool in git ssh-keygen openssl python3 mmdebstrap podman newuidmap rauc mksquashfs; do
	command -v "$tool" >/dev/null || die "$tool not found, see Requirements in README.md"
done

mkdir -p "$WORK" "$BUILD/$CONFIG"
exec 9> "$BUILD/lock"
flock -n 9 || die "another build is running"

if [[ "${2:-}" == clean ]]; then
	# run.sh, update.sh and publish.sh use the newest file of each type
	keep=" "
	for type in img raucb app; do
		file="$(newest "$CONFIG" "$type" 2>/dev/null)" || continue
		keep+="$(basename "$(dirname "$file")") "
	done
	step "Deleting old builds of $CONFIG"
	while read -r version; do
		[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9]+)?$ ]] || continue
		if [[ "$keep" == *" $version "* ]]; then
			echo "keep   $version"
		else
			echo "delete $version"
			rm -rf "${BUILD:?}/$CONFIG/$version"
		fi
	done < <(ls "$BUILD/$CONFIG" | sort -V)
	exit 0
fi

if [[ ! -d "$RIG" ]]; then
	step "Downloading rpi-image-gen $RIG_TAG"
	git -c advice.detachedHead=false clone -q --depth 1 --branch "$RIG_TAG" "$RIG_URL" "$RIG"
fi
[[ "$(git -C "$RIG" rev-parse HEAD)" == "$RIG_COMMIT" ]] ||
	die "$RIG is not at $RIG_TAG ($RIG_COMMIT); move it away and run again"

(umask 077; mkdir -p "$KEYS")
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

# Every build gets a new number, also a failed one
RELEASE="$(cat "$DIR/config/$CONFIG/VERSION")"
[[ "$RELEASE" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || die "config/$CONFIG/VERSION must look like 1.2 or 1.2.3"
last=0
[[ ! -f "$COUNTER" ]] || last="$(< "$COUNTER")"
NUMBER="${BUILD_NUMBER:-$((last + 1))}"
[[ "$NUMBER" =~ ^[1-9][0-9]*$ ]] || die "the build number must be a positive number, not '$NUMBER'"
((NUMBER <= last)) || echo "$NUMBER" > "$COUNTER"
# 1.2 -> 1.2.<number>, 1.2.3 -> 1.2.3-<number>: RAUC does not accept four parts
VERSION="$RELEASE.$NUMBER"
[[ "$RELEASE" != *.*.* ]] || VERSION="$RELEASE-$NUMBER"
NAME="$CONFIG-$VERSION"
OUT="$BUILD/$CONFIG/$VERSION"
[[ ! -e "$OUT" ]] || die "$OUT exists already"
# In the image also the source's commit, for support. Devices do not compare it.
FULL_VERSION="$VERSION+$(git -C "$DIR" describe --always --dirty --exclude='*')"

# podman unshare: the files in work/ belong to the build's own user IDs
cleanup() {
	podman unshare rm -rf "$WORK"/{tmp.*,chroot-*,deploy-*,image-*}
}
cleanup     # left by a build that was killed
trap cleanup EXIT
TMP="$(mktemp -d -p "$WORK")"
mkdir "$TMP/out" "$TMP/bundle"

step "Building $NAME"
list="$(containers "$CONFIG")"
if [[ -n "$list" ]]; then
	step "Fetching containers"
	mapfile -t files <<< "$list"
	(cd "$DIR/config" && python3 "$DIR/lib/containers.py" "$CONFIG" "$VERSION" "$TMP/out" "${files[@]}")
	openssl cms -sign -binary -nodetach -outform DER -md sha256 -in "$TMP/out/compose.yaml" \
		-out "$TMP/out/$NAME.app" -signer "$UPDATE_CERT" -inkey "$UPDATE_KEY"
elif [[ -n "$ONLY_CONTAINERS" ]]; then
	die "config/$CONFIG/config.yaml lists no containers"
fi

if [[ -z "$ONLY_CONTAINERS" ]]; then
	step "Building the system"
	"$RIG/rpi-image-gen" build -S "$DIR" -B "$WORK" -c "$DIR/config/$CONFIG/config.yaml" -- \
		IGconf_image_name="$CONFIG" \
		IGconf_device_hostname="$CONFIG" \
		IGconf_ssh_pubkey_user1="$SSH_KEY.pub" \
		IGconf_fwupdate_keyring="$UPDATE_CERT" \
		IGconf_fwapp_preload="$TMP/out" \
		IGconf_artefact_version="$FULL_VERSION"
	built="$WORK/image-$CONFIG-$FULL_VERSION"

	# The boot filesystem comes last: without it an interrupted update cannot start
	step "Signing the system update"
	ln "$built/system.erofs" "$TMP/bundle/system.img"
	ln "$built/boot.vfat" "$TMP/bundle/boot.img"
	cat > "$TMP/bundle/manifest.raucm" <<-EOF
		[update]
		compatible=$CONFIG
		version=$FULL_VERSION

		[bundle]
		format=verity

		[image.system]
		filename=system.img

		[image.boot]
		filename=boot.img
	EOF
	rauc bundle --cert="$UPDATE_CERT" --key="$UPDATE_KEY" --keyring="$UPDATE_CERT" \
		"$TMP/bundle" "$TMP/out/$NAME.raucb"
	mv "$built/$CONFIG.img" "$TMP/out/$NAME.img"
	cp "$WORK/deploy-$FULL_VERSION"/*.sbom.zst "$TMP/out/$NAME.sbom.zst"
fi

# Only a complete build gets its directory
mv "$TMP/out" "$OUT"
step "Done: $OUT"
ls -sh "$OUT"
