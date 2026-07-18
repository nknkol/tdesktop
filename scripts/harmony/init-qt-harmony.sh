#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
QT_SRC_ROOT="${QT_SRC_ROOT:-"$ROOT_DIR/third_party/qt"}"
APPLY_PATCHES="${APPLY_PATCHES:-1}"
FETCH="${FETCH:-1}"

source "$SCRIPT_DIR/qt-sources.env"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
	printf '%s\n' \
		'Usage: ./scripts/harmony/init-qt-harmony.sh [options]' \
		'' \
		'Options:' \
		'  --qt-src-root PATH   Qt source root, default ./third_party/qt' \
		'  --no-fetch           Do not fetch missing commits for existing checkouts.' \
		'  --no-patches         Only clone/checkout pinned Qt sources.' \
		'  -h, --help           Show this help.'
}

module_repo() {
	case "$1" in
	qtbase) printf '%s\n' "$QTBASE_REPO" ;;
	qtsvg) printf '%s\n' "$QTSVG_REPO" ;;
	qtimageformats) printf '%s\n' "$QTIMAGEFORMATS_REPO" ;;
	qtshadertools) printf '%s\n' "$QTSHADERTOOLS_REPO" ;;
	*) die "unknown Qt module: $1" ;;
	esac
}

module_commit() {
	case "$1" in
	qtbase) printf '%s\n' "$QTBASE_COMMIT" ;;
	qtsvg) printf '%s\n' "$QTSVG_COMMIT" ;;
	qtimageformats) printf '%s\n' "$QTIMAGEFORMATS_COMMIT" ;;
	qtshadertools) printf '%s\n' "$QTSHADERTOOLS_COMMIT" ;;
	*) die "unknown Qt module: $1" ;;
	esac
}

ensure_commit_available() {
	local target="$1"
	local repo="$2"
	local commit="$3"
	if git -C "$target" cat-file -e "$commit^{commit}" 2>/dev/null; then
		return 0
	fi
	if [[ "$FETCH" != 1 ]]; then
		die "$target does not have pinned commit $commit"
	fi
	log "fetch $(basename "$target") $commit"
	git -C "$target" fetch origin "$commit" >/dev/null 2>&1 \
		|| git -C "$target" fetch "$repo" "$commit"
}

checkout_module() {
	local name="$1"
	local repo
	local commit
	local target
	local current
	local status
	local origin
	repo="$(module_repo "$name")"
	commit="$(module_commit "$name")"
	target="$QT_SRC_ROOT/$name"

	if [[ -e "$target" && ! -d "$target/.git" ]]; then
		die "$target exists but is not a git checkout"
	fi
	if [[ ! -d "$target/.git" ]]; then
		mkdir -p "$QT_SRC_ROOT"
		log "clone $name"
		git clone "$repo" "$target"
	fi

	origin="$(git -C "$target" remote get-url origin 2>/dev/null || true)"
	if [[ -n "$origin" && "$origin" != "$repo" ]]; then
		warn "$name origin is $origin, pinned source records $repo"
	fi

	current="$(git -C "$target" rev-parse HEAD)"
	status="$(git -C "$target" status --short)"
	if [[ "$current" != "$commit" ]]; then
		if [[ -n "$status" ]]; then
			die "$target has local changes and is not at pinned commit $commit"
		fi
		ensure_commit_available "$target" "$repo" "$commit"
		log "checkout $name $commit"
		git -C "$target" checkout --detach "$commit"
	else
		log "$name pinned at $commit"
	fi
}

while [[ $# -gt 0 ]]; do
	case "$1" in
	--qt-src-root)
		QT_SRC_ROOT="$2"
		shift
		;;
	--qt-src-root=*)
		QT_SRC_ROOT="${1#*=}"
		;;
	--no-fetch)
		FETCH=0
		;;
	--no-patches)
		APPLY_PATCHES=0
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

checkout_module qtbase
checkout_module qtsvg
checkout_module qtimageformats
checkout_module qtshadertools

if [[ "$APPLY_PATCHES" == 1 ]]; then
	QT_SRC_ROOT="$QT_SRC_ROOT" "$SCRIPT_DIR/apply-qt-patches-harmony.sh"
fi

log "Qt sources ready in $QT_SRC_ROOT"
