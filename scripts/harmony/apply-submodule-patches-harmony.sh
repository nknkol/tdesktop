#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
PATCH_ROOT="${PATCH_ROOT:-"$ROOT_DIR/patches/submodules"}"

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

require_git_worktree() {
	if ! git -C "$1" rev-parse --git-dir >/dev/null 2>&1; then
		die "missing git worktree: $1"
	fi
}

source_for_module() {
	case "$1" in
	cmake)
		printf '%s\n' "$ROOT_DIR/cmake"
		;;
	TooManyCooks)
		printf '%s\n' "$ROOT_DIR/Telegram/ThirdParty/TooManyCooks"
		;;
	lib_base)
		printf '%s\n' "$ROOT_DIR/Telegram/lib_base"
		;;
	lib_spellcheck)
		printf '%s\n' "$ROOT_DIR/Telegram/lib_spellcheck"
		;;
	lib_ui)
		printf '%s\n' "$ROOT_DIR/Telegram/lib_ui"
		;;
	lib_webrtc)
		printf '%s\n' "$ROOT_DIR/Telegram/lib_webrtc"
		;;
	lib_webview)
		printf '%s\n' "$ROOT_DIR/Telegram/lib_webview"
		;;
	*)
		die "unsupported submodule: $1"
		;;
	esac
}

apply_patch_file() {
	local module="$1"
	local patch="$2"
	local source
	source="$(source_for_module "$module")"
	require_dir "$source"
	require_git_worktree "$source"
	require_file "$patch"
	if [[ "$module" == lib_webrtc \
		&& -f "$source/webrtc/platform/ohos/webrtc_environment_ohos.cpp" \
		&& -f "$source/webrtc/platform/ohos/webrtc_environment_ohos.h" ]] \
		&& grep -q 'DESKTOP_APP_OHOS' "$source/CMakeLists.txt" \
		&& grep -q 'OH_AudioStreamBuilder_Create' \
			"$source/webrtc/details/webrtc_openal_adm.cpp"; then
		log "skip already applied submodule $module/${patch##*/}"
		return
	fi
	if git -C "$source" apply --check "$patch" >/dev/null 2>&1; then
		log "apply submodule $module/${patch##*/}"
		git -C "$source" apply "$patch"
	elif git -C "$source" apply --reverse --check "$patch" >/dev/null 2>&1; then
		log "skip already applied submodule $module/${patch##*/}"
	else
		die "cannot apply $patch"
	fi
}

apply_module_series() {
	local module="$1"
	local series="$PATCH_ROOT/$module/series"
	require_file "$series"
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
		apply_module_series cmake
		apply_module_series TooManyCooks
		apply_module_series lib_base
		apply_module_series lib_spellcheck
		apply_module_series lib_ui
		apply_module_series lib_webrtc
		apply_module_series lib_webview
	fi
}

main "$@"
