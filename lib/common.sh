# Shared by the scripts in the main directory, which set DIR before including it
BUILD="$DIR/build"
KEYS="$DIR/config/keys"
RIG="$BUILD/rpi-image-gen"

step() { printf '\n==> %s\n' "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

# A configuration is a directory in config/ with a config.yaml
list_configs() { (cd "$DIR/config" && printf '%s\n' */config.yaml | sed 's|/config.yaml$||'); }

# Check the name of a configuration
need_config() {
	[[ "${1:-}" =~ ^[a-z0-9][a-z0-9-]*$ && -f "$DIR/config/$1/config.yaml" ]] && return
	{
		[[ -z "${1:-}" ]] || echo "ERROR: no configuration '$1'"
		echo "$USAGE"
		echo "Configurations:"
		list_configs | sed 's/^/  /'
	} >&2
	exit 1
}

# All settings of a configuration, with its includes, as IGconf_<section>_<name>="<value>"
settings() {
	local tmp
	tmp="$(mktemp -d)"
	"$RIG/rpi-image-gen" config "$DIR/config/$1/config.yaml" --path "$DIR/config" \
		--write-to "$tmp/env" &> "$tmp/log" ||
		{ cat "$tmp/log" >&2; rm -r "$tmp"; die "cannot read config/$1/config.yaml"; }
	cat "$tmp/env"
	rm -r "$tmp"
}

# Compose files of a configuration. An empty entry removes an inherited container.
containers() {
	local all
	all="$(settings "$1" | sed -n 's/^IGconf_containers_//p')" || exit 1
	# rpi-image-gen turns the names into shell variables
	! grep -qvE '^([a-z0-9_]+=.*)?$' <<< "$all" ||
		die "config/$1: names under containers: can only have a-z, 0-9 and _"
	sed -n 's/^[^=]*="\(..*\)"$/\1/p' <<< "$all"
}
has_containers() { [[ -n "$(containers "$1")" ]]; }

# Newest file <config>-<version>.<type> of a configuration: newest <config> <type>
newest() {
	local files=("$BUILD/$1"/*/"$1"-*."$2")
	[[ -e "${files[0]}" ]] || die "no .$2 file in $BUILD/$1, run ./build.sh $1 first"
	printf '%s\n' "${files[@]}" | sort -V | tail -1
}
