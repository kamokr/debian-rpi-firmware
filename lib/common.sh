# Shared by the scripts in the main directory, which set DIR before including it
BUILD="$DIR/build"
KEYS="$DIR/config/keys"

step() { printf '\n==> %s\n' "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

# Check the name of a configuration
need_config() {
	[[ "${1:-}" =~ ^[a-z0-9][a-z0-9-]*$ && -f "$DIR/config/$1.yaml" ]] && return
	{
		[[ -z "${1:-}" ]] || echo "ERROR: no configuration '$1'"
		echo "$USAGE"
		echo "Configurations:"
		(cd "$DIR/config" && printf '  %s\n' *.yaml | sed 's/\.yaml$//')
	} >&2
	exit 1
}

# Newest file <config>-<version>.<type> of a configuration: newest <config> <type>
newest() {
	local files=("$BUILD/$1"/*/"$1"-*."$2")
	[[ -e "${files[0]}" ]] || die "no .$2 file in $BUILD/$1, run ./build.sh $1 first"
	printf '%s\n' "${files[@]}" | sort -V | tail -1
}
