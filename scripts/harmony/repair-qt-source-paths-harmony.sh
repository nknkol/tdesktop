#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
QT_SRC_ROOT="${QT_SRC_ROOT:-"$ROOT_DIR/third_party/qt"}"
QT_SRC="${QT_SRC:-"$QT_SRC_ROOT/qtbase"}"
OLD_QT_SRC="${OLD_QT_SRC:-"$ROOT_DIR/qtbase"}"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

if [[ $# -eq 0 ]]; then
	die "usage: $0 QT_BUILD_OR_INSTALL_DIR [...]"
fi
if [[ "$OLD_QT_SRC" == "$QT_SRC" ]]; then
	exit 0
fi
if [[ ! -d "$QT_SRC" ]]; then
	die "missing Qt source directory: $QT_SRC"
fi

for prefix in "$@"; do
	[[ -d "$prefix" ]] || continue

	roots=()
	for root in \
		"$prefix/CMakeFiles" \
		"$prefix/config.tests" \
		"$prefix/include" \
		"$prefix/lib/cmake" \
		"$prefix/lib/pkgconfig" \
		"$prefix/bin" \
		"$prefix/mkspecs"
	do
		[[ -d "$root" ]] && roots+=("$root")
	done

	scan_files=()
	for file in \
		"$prefix/CMakeCache.txt" \
		"$prefix/build.ninja" \
		"$prefix/cmake_install.cmake" \
		"$prefix/install_manifest.txt" \
		"$prefix/config.summary" \
		"$prefix/config.redo"
	do
		[[ -f "$file" ]] && scan_files+=("$file")
	done
	while IFS= read -r file; do
		scan_files+=("$file")
	done < <(
		find "$prefix" -type f \( \
			-name CMakeCache.txt \
			-o -name build.ninja \
			-o -name cmake_install.cmake \
			-o -name CTestTestfile.cmake \
			-o -name '*.cmake' \
			-o -name '*.json' \
			-o -name '*.txt' \
			-o -name '*.d' \
			-o -name deps \
			-o -name '*_header_check_exceptions' \
			-o -name '*_syncqt_args' \
			-o -name '*_syncqt_all_args' \
		\) 2>/dev/null
	)
	(( ${#roots[@]} > 0 || ${#scan_files[@]} > 0 )) || continue

	files=()
	while IFS= read -r file; do
		files+=("$file")
	done < <(grep -RIl -- "$OLD_QT_SRC" "${roots[@]}" "${scan_files[@]}" 2>/dev/null || true)
	(( ${#files[@]} > 0 )) || continue

	log "修复 Qt 源码路径: $prefix"
	OLD_QT_SOURCE="$OLD_QT_SRC" NEW_QT_SOURCE="$QT_SRC" \
		perl -0pi -e 's{\Q$ENV{OLD_QT_SOURCE}\E}{$ENV{NEW_QT_SOURCE}}g' "${files[@]}"
done
