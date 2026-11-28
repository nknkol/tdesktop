#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
PATCH_ROOT="${PATCH_ROOT:-"$ROOT_DIR/patches"}"
DEPS_SRC_ROOT="${DEPS_SRC_ROOT:-"$ROOT_DIR/.build/build-deps-ohos/src"}"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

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

source_for_module() {
	local module="$1"
	case "$module" in
	ada)
		printf '%s\n' "${ADA_SRC:-"$DEPS_SRC_ROOT/ada"}"
		;;
	opus)
		printf '%s\n' "${OPUS_SRC:-"$DEPS_SRC_ROOT/opus"}"
		;;
	openal-soft)
		printf '%s\n' "${OPENAL_SRC:-"$DEPS_SRC_ROOT/openal-soft"}"
		;;
	openssl)
		printf '%s\n' "${OPENSSL_SRC:-"$DEPS_SRC_ROOT/openssl"}"
		;;
	tde2e)
		printf '%s\n' "${TDE2E_SRC:-"$DEPS_SRC_ROOT/tde2e"}"
		;;
	tg_owt)
		printf '%s\n' "${TG_OWT_SRC:-"$DEPS_SRC_ROOT/tg_owt"}"
		;;
	*)
		die "unsupported dependency module: $module"
		;;
	esac
}

patch_with_added_files_applied() {
	local source="$1"
	local patch="$2"
	local path
	local expected
	local actual
	local found=0
	local -a excludes=()
	while IFS=$'\t' read -r path expected; do
		found=1
		if [[ ! -f "$source/$path" ]]; then
			return 1
		fi
		actual="$(git -C "$source" hash-object "$path")"
		if [[ "$actual" != "$expected"* ]]; then
			return 1
		fi
		excludes+=("--exclude=$path")
	done < <(awk '
		/^diff --git / {
			path = $4
			sub(/^b\//, "", path)
		}
		/^index 0000000\.\./ {
			hash = $2
			sub(/^0000000\.\./, "", hash)
			print path "\t" hash
		}
	' "$patch")
	if [[ "$found" != 1 ]]; then
		return 1
	fi
	git -C "$source" apply \
		--reverse \
		--check \
		"${excludes[@]}" \
		"$patch" >/dev/null 2>&1
}

apply_patch_file() {
	local module="$1"
	local patch="$2"
	local source
	source="$(source_for_module "$module")"
	require_dir "$source"
	require_file "$patch"
	if git -C "$source" apply --check "$patch" >/dev/null 2>&1; then
		log "apply $module/${patch##*/}"
		git -C "$source" apply "$patch"
	elif git -C "$source" apply --reverse --check "$patch" >/dev/null 2>&1; then
		log "skip already applied $module/${patch##*/}"
	elif patch_with_added_files_applied "$source" "$patch"; then
		log "skip already applied $module/${patch##*/}"
	else
		die "cannot apply $patch"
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
	if [[ $# -gt 0 ]]; then
		local module
		for module in "$@"; do
			apply_module_series "$module"
		done
	else
		apply_module_series ada
		apply_module_series opus
		apply_module_series openal-soft
		apply_module_series openssl
		apply_module_series tde2e
		apply_module_series tg_owt
	fi
}

main "$@"
