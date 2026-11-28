#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BUILD_ROOT="${BUILD_ROOT:-"$ROOT_DIR/.build"}"
HOST_QT_DIR="${HOST_QT_DIR:-"$BUILD_ROOT/build-qt-host"}"
BACKUP_DIR="${BACKUP_DIR:-"$HOST_QT_DIR/.rpath-backup"}"
READELF="${READELF:-"$(command -v llvm-readelf || true)"}"
PATCHELF="${PATCHELF:-"$(command -v patchelf || true)"}"
OBJCOPY="${OBJCOPY:-"$(command -v llvm-objcopy || true)"}"
STRIP="${STRIP:-"$(command -v llvm-strip || true)"}"
SIGN_TOOL="${SIGN_TOOL:-"$(command -v binary-sign-tool-fix || true)"}"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

host_elves() {
	find "$HOST_QT_DIR/libexec" "$HOST_QT_DIR/bin" "$HOST_QT_DIR/lib" \
		-maxdepth 1 -type f \( -name '*.so' -o -name '*.so.*' -o -perm -u+x \) 2>/dev/null
}

runpath_of() {
	"$READELF" -d "$1" 2>/dev/null \
		| grep -E 'RUNPATH|RPATH' \
		| sed 's/.*\[//; s/\].*//'
}

resolve_entry() {
	local entry="$1"
	local pattern='^(.*)/Cellar/([^/]+)/[^/]+(/.*)?$'
	if [[ ! "$entry" =~ $pattern ]]; then
		printf '%s\n' "$entry"
		return
	fi
	local prefix
	prefix="$(brew --prefix "${BASH_REMATCH[2]}" 2>/dev/null || true)"
	if [[ -z "$prefix" ]]; then
		printf '%s\n' "$entry"
		return
	fi
	local replacement="$prefix${BASH_REMATCH[3]}"
	if [[ -d "$replacement" ]]; then
		printf '%s\n' "$replacement"
	else
		printf '%s\n' "$entry"
	fi
}

rewritten_runpath() {
	local current="$1"
	local entry fixed
	local -a entries rewritten
	local stale=0
	IFS=':' read -r -a entries <<< "$current"
	for entry in "${entries[@]}"; do
		[[ -n "$entry" ]] || continue
		if [[ ! -d "$entry" ]]; then
			fixed="$(resolve_entry "$entry")"
			if [[ "$fixed" != "$entry" ]]; then
				stale=1
				entry="$fixed"
			fi
		fi
		rewritten+=("$entry")
	done
	[[ "$stale" == 1 ]] || return 1
	IFS=:; printf '%s' "${rewritten[*]}"
}

replace_sealed_file() {
	local file="$1" replacement="$2"
	local mode
	mode="$(stat -c '%a' "$file")"
	mkdir -p "$BACKUP_DIR"
	cp -p "$file" "$BACKUP_DIR/$(basename "$file")"
	rm -f "$file"
	cp "$replacement" "$file"
	chmod "$mode" "$file"
}

repair_file() {
	local file="$1"
	local current
	current="$(runpath_of "$file" || true)"
	[[ -n "$current" ]] || return 0
	local joined
	joined="$(rewritten_runpath "$current")" || return 0
	local work="$WORK_DIR/tool"
	local signed="$WORK_DIR/tool.signed"
	cp "$file" "$work"
	"$PATCHELF" --set-rpath "$joined" "$work"
	"$OBJCOPY" --remove-section .codesign "$work" 2>/dev/null || true
	"$STRIP" "$work" 2>/dev/null || true
	"$SIGN_TOOL" sign -selfSign 1 -inFile "$work" -outFile "$signed" >/dev/null
	replace_sealed_file "$file" "$signed"
	log "repaired ${file#"$HOST_QT_DIR"/}"
}

main() {
	[[ -d "$HOST_QT_DIR" ]] || die "missing directory: $HOST_QT_DIR"
	for tool in READELF PATCHELF OBJCOPY STRIP SIGN_TOOL; do
		[[ -n "${!tool}" ]] || die "missing $tool"
	done
	while IFS= read -r file; do
		repair_file "$file"
	done < <(host_elves)
}

main "$@"
