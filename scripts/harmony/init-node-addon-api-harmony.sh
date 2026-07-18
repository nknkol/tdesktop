#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BUILD_ROOT="${BUILD_ROOT:-"$ROOT_DIR/.build"}"
NODE_ADDON_API_BUILD="${NODE_ADDON_API_BUILD:-"$BUILD_ROOT/build-node-addon-api"}"

source "$SCRIPT_DIR/node-addon-api.env"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
	printf '%s\n' \
		'Usage: ./scripts/harmony/init-node-addon-api-harmony.sh [options]' \
		'' \
		'Options:' \
		'  --prefix PATH   Install prefix, default .build/build-node-addon-api' \
		'  -h, --help      Show this help.'
}

while [[ $# -gt 0 ]]; do
	case "$1" in
	--prefix)
		NODE_ADDON_API_BUILD="$2"
		shift
		;;
	--prefix=*)
		NODE_ADDON_API_BUILD="${1#*=}"
		;;
	-h|--help)
		usage
		exit 0
		;;
	*)
		die "unknown argument: $1"
		;;
	esac
	shift
done

if [[ -f "$NODE_ADDON_API_BUILD/node_modules/node-addon-api/napi.h" ]]; then
	actual="$(node -p "require('$NODE_ADDON_API_BUILD/node_modules/node-addon-api/package.json').version")"
	if [[ "$actual" == "$NODE_ADDON_API_VERSION" ]]; then
		log "node-addon-api $actual ready in $NODE_ADDON_API_BUILD"
		exit 0
	fi
	die "$NODE_ADDON_API_BUILD has node-addon-api $actual, expected $NODE_ADDON_API_VERSION"
fi

command -v npm >/dev/null 2>&1 || die "missing npm"
mkdir -p "$NODE_ADDON_API_BUILD"
if [[ ! -f "$NODE_ADDON_API_BUILD/package.json" ]]; then
	printf '%s\n' \
		'{' \
		'  "private": true,' \
		'  "dependencies": {}' \
		'}' > "$NODE_ADDON_API_BUILD/package.json"
fi

log "install node-addon-api $NODE_ADDON_API_VERSION"
npm install \
	--prefix "$NODE_ADDON_API_BUILD" \
	--save-exact \
	--ignore-scripts \
	--omit=dev \
	"node-addon-api@$NODE_ADDON_API_VERSION"

test -f "$NODE_ADDON_API_BUILD/node_modules/node-addon-api/napi.h" \
	|| die "node-addon-api install did not produce napi.h"
log "node-addon-api ready in $NODE_ADDON_API_BUILD"
