#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BUILD_ROOT="${BUILD_ROOT:-"$ROOT_DIR/.build"}"
HOST_TOOLS_ROOT="${HOST_TOOLS_ROOT:-"$BUILD_ROOT/build-host-tools/install"}"
QT_DIR="${QT_DIR:-"$BUILD_ROOT/build-qt-ohos"}"
QT_HOST_DIR="${QT_HOST_DIR:-"$BUILD_ROOT/build-qt-host"}"
OHOS_SDK_ROOT="${OHOS_SDK_ROOT:-"/storage/Users/currentUser/.harmonybrew/opt/ohos-sdk"}"
BUILD_JOBS="${BUILD_JOBS:-$(nproc 2>/dev/null || echo 4)}"
CLEAN="${CLEAN:-0}"
LLVM_OBJCOPY="${LLVM_OBJCOPY:-"$OHOS_SDK_ROOT/native/llvm/bin/llvm-objcopy"}"
SIGN_TOOL="${SIGN_TOOL:-"$(command -v binary-sign-tool-fix 2>/dev/null || true)"}"
source "$SCRIPT_DIR/host-tools-harmony.sh"
harmony_host_tools_init "$HOST_TOOLS_ROOT"

QT_SRC_ROOT="${QT_SRC_ROOT:-"$ROOT_DIR/third_party/qt"}"
QTSVG_SRC="${QTSVG_SRC:-"$QT_SRC_ROOT/qtsvg"}"
QTSVG_BUILD="${QTSVG_BUILD:-"$BUILD_ROOT/build-qtsvg-ohos"}"
QTIMAGEFORMATS_SRC="${QTIMAGEFORMATS_SRC:-"$QT_SRC_ROOT/qtimageformats"}"
QTIMAGEFORMATS_BUILD="${QTIMAGEFORMATS_BUILD:-"$BUILD_ROOT/build-qtimageformats-ohos"}"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

source "$SCRIPT_DIR/build-options-harmony.sh"
setup_harmony_build_options Release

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

sign_qt_addon_elfs() {
	require_file "$LLVM_OBJCOPY"
	require_file "$SIGN_TOOL"
	local relative
	local path
	local signed
	for relative in \
		lib/libQt6Svg.so \
		lib/libQt6SvgWidgets.so \
		plugins/iconengines/libqsvgicon.so \
		plugins/imageformats/libqsvg.so \
		plugins/imageformats/libqicns.so \
		plugins/imageformats/libqtga.so \
		plugins/imageformats/libqtiff.so \
		plugins/imageformats/libqwbmp.so \
		plugins/imageformats/libqwebp.so
	do
		path="$QT_DIR/$relative"
		require_file "$path"
		"$LLVM_OBJCOPY" --remove-section .codesign "$path" "$path"
		signed="$path.codesign"
		"$SIGN_TOOL" sign -selfSign 1 -inFile "$path" -outFile "$signed"
		mv -f "$signed" "$path"
	done
}

ensure_cmake_source_matches() {
	local build="$1"
	local source="$2"
	local cache="$build/CMakeCache.txt"
	local cached=""
	if [[ -f "$cache" ]]; then
		cached="$(sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "$cache" | tail -n 1)"
	fi
	if [[ -n "$cached" && "$cached" != "$source" ]]; then
		die "$build was configured for $cached.
Current source is $source.
Re-run with CLEAN=1 if you want to rebuild this Qt add-on tree."
	fi
}

configure_and_install() {
	local source="$1"
	local build="$2"
	local name="$3"
	require_dir "$source"
	if [[ "$CLEAN" == 1 ]]; then
		rm -rf "$build"
	fi
	ensure_cmake_source_matches "$build" "$source"
	log "configure $name ($HARMONY_BUILD_OPTIONS_SIGNATURE)"
	"$QT_DIR/bin/qt-cmake" -S "$source" -B "$build" -G Ninja \
		-DCMAKE_MAKE_PROGRAM="$HARMONY_NINJA" \
		-DQT_HOST_PATH="$QT_HOST_DIR" \
		-DOHOS_SDK_ROOT="$OHOS_SDK_ROOT" \
		-DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
		"${CMAKE_OPTIMIZATION_ARGS[@]}" \
		-DQT_BUILD_TESTS=OFF \
		-DQT_BUILD_EXAMPLES=OFF \
		-DQT_GENERATE_SBOM=OFF
	log "build/install $name"
	cmake --build "$build" --target install --parallel "$BUILD_JOBS"
	printf '%s\n' "$HARMONY_BUILD_OPTIONS_SIGNATURE" \
		> "$build/.harmony-build-options"
}

verify_qt_addons() {
	local path
	for path in \
		lib/libQt6Svg.so \
		plugins/iconengines/libqsvgicon.so \
		plugins/imageformats/libqsvg.so \
		plugins/imageformats/libqwebp.so
	do
		require_file "$QT_DIR/$path"
	done
	if ! grep -q 'WEBP .* yes' "$QTIMAGEFORMATS_BUILD/config.summary"; then
		die "qtimageformats was built without WEBP support"
	fi
}

qt_addons_ready() {
	local path
	local build
	for path in \
		lib/libQt6Svg.so \
		plugins/iconengines/libqsvgicon.so \
		plugins/imageformats/libqsvg.so \
		plugins/imageformats/libqwebp.so
	do
		[[ -f "$QT_DIR/$path" ]] || return 1
	done
	for build in "$QTSVG_BUILD" "$QTIMAGEFORMATS_BUILD"; do
		[[ -f "$build/.harmony-build-options" ]] || return 1
		[[ "$(cat "$build/.harmony-build-options")" \
			== "$HARMONY_BUILD_OPTIONS_SIGNATURE" ]] || return 1
	done
	[[ -f "$QTIMAGEFORMATS_BUILD/config.summary" ]] || return 1
	grep -q 'WEBP .* yes' "$QTIMAGEFORMATS_BUILD/config.summary"
}

main() {
	require_file "$QT_DIR/bin/qt-cmake"
	require_dir "$QT_HOST_DIR"
	if [[ "$CLEAN" != 1 ]] && qt_addons_ready; then
		sign_qt_addon_elfs
		log "Qt addons already ready in $QT_DIR"
		return 0
	fi
	configure_and_install "$QTSVG_SRC" "$QTSVG_BUILD" qtsvg
	configure_and_install "$QTIMAGEFORMATS_SRC" "$QTIMAGEFORMATS_BUILD" qtimageformats
	verify_qt_addons
	sign_qt_addon_elfs
	log "Qt addons ready in $QT_DIR"
}

main "$@"
