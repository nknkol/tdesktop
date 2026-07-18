#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
PATCH_ROOT="${PATCH_ROOT:-"$ROOT_DIR/patches"}"
QT_SRC_ROOT="${QT_SRC_ROOT:-"$ROOT_DIR/third_party/qt"}"
QTBASE_SRC="${QTBASE_SRC:-"$QT_SRC_ROOT/qtbase"}"
QTSVG_SRC="${QTSVG_SRC:-"$QT_SRC_ROOT/qtsvg"}"
QTIMAGEFORMATS_SRC="${QTIMAGEFORMATS_SRC:-"$QT_SRC_ROOT/qtimageformats"}"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

apply_patch_file() {
	local module="$1"
	local patch="$2"
	local source
	case "$module" in
	qtbase)
		source="$QTBASE_SRC"
		;;
	qtsvg)
		source="$QTSVG_SRC"
		;;
	qtimageformats)
		source="$QTIMAGEFORMATS_SRC"
		;;
	*)
		die "unsupported Qt module: $module"
		;;
	esac
	require_dir "$source"
	require_file "$patch"
	if git -C "$source" apply --check "$patch" >/dev/null 2>&1; then
		log "apply $module/${patch##*/}"
		git -C "$source" apply "$patch"
	elif git -C "$source" apply --reverse --check "$patch" >/dev/null 2>&1; then
		log "skip already applied $module/${patch##*/}"
	else
		die "cannot apply $patch"
	fi
}

require_file() {
	if [[ ! -f "$1" ]]; then
		die "missing file: $1"
	fi
}

require_dir() {
	if [[ ! -d "$1" ]]; then
		die "missing directory: $1"
	fi
}

apply_module_series() {
	local module="$1"
	local series="$PATCH_ROOT/$module/series"
	if [[ ! -f "$series" ]]; then
		return
	fi
	while IFS= read -r entry || [[ -n "$entry" ]]; do
		entry="${entry%%#*}"
		entry="${entry#"${entry%%[![:space:]]*}"}"
		entry="${entry%"${entry##*[![:space:]]}"}"
		if [[ -z "$entry" ]]; then
			continue
		fi
		apply_patch_file "$module" "$PATCH_ROOT/$module/$entry"
	done < "$series"
}

main() {
	apply_module_series qtbase
	apply_module_series qtsvg
	apply_module_series qtimageformats
}

main "$@"
