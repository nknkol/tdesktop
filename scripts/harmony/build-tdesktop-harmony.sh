#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BUILD_ROOT="${BUILD_ROOT:-"$ROOT_DIR/.build"}"
HOST_TOOLS_ROOT="${HOST_TOOLS_ROOT:-"$BUILD_ROOT/build-host-tools/install"}"
BUILD_DIR="${BUILD_DIR:-"$BUILD_ROOT/build-tdesktop-ohos"}"
QT_DIR="${QT_DIR:-"$BUILD_ROOT/build-qt-ohos"}"
QT_HOST_DIR="${QT_HOST_DIR:-"$BUILD_ROOT/build-qt-host"}"
QT_SRC_ROOT="${QT_SRC_ROOT:-"$ROOT_DIR/third_party/qt"}"
QT_SRC="${QT_SRC:-"$QT_SRC_ROOT/qtbase"}"
DEPS_DIR="${DEPS_DIR:-"$BUILD_ROOT/build-deps-ohos/install"}"
RUNTIME_DEPS_DIR="${RUNTIME_DEPS_DIR:-"$BUILD_ROOT/build-runtime-ohos/install"}"
HARMONYOS_PACKAGE_DIR="${HARMONYOS_PACKAGE_DIR:-"$ROOT_DIR/harmonyos"}"
HARMONYOS_BUILD_DIR="${HARMONYOS_BUILD_DIR:-"$BUILD_ROOT/harmonyos-generated"}"
OHOS_SDK_ROOT="${OHOS_SDK_ROOT:-"/storage/Users/currentUser/.harmonybrew/opt/ohos-sdk"}"
OHOS_ARCH="${OHOS_ARCH:-arm64-v8a}"
BUILD_JOBS="${BUILD_JOBS:-$(nproc 2>/dev/null || echo 4)}"
CLEAN="${CLEAN:-0}"
CONFIGURE_ONLY="${CONFIGURE_ONLY:-0}"
BUILD_TARGET="${BUILD_TARGET:-Telegram}"
DEFAULT_TMPDIR="/data/storage/el2/base/files/tmp"
if [[ -z "${TMPDIR:-}" || ! -d "$TMPDIR" ]]; then
	TMPDIR="$DEFAULT_TMPDIR"
fi
mkdir -p "$TMPDIR"
export TMPDIR
source "$SCRIPT_DIR/host-tools-harmony.sh"
harmony_host_tools_init "$HOST_TOOLS_ROOT"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

source "$SCRIPT_DIR/build-options-harmony.sh"
setup_harmony_build_options Debug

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

repair_qt_source_paths() {
	QT_SRC="$QT_SRC" "$SCRIPT_DIR/repair-qt-source-paths-harmony.sh" \
		"$QT_DIR" \
		"$QT_HOST_DIR"
}

configure_telegram() {
	require_file "$QT_DIR/bin/qt-cmake"
	require_dir "$QT_HOST_DIR"
	require_dir "$QT_SRC"
	require_dir "$DEPS_DIR"
	require_dir "$RUNTIME_DEPS_DIR"
	require_dir "$HARMONYOS_PACKAGE_DIR"
	repair_qt_source_paths
	if [[ "$CLEAN" == 1 ]]; then
		rm -rf "$BUILD_DIR"
	fi
	export OHOS_SDK_ROOT
	export PKG_CONFIG_PATH="$DEPS_DIR/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
	"$QT_DIR/bin/qt-cmake" -S "$ROOT_DIR" -B "$BUILD_DIR" -G Ninja \
		-DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
		-DCMAKE_C_FLAGS_DEBUG="-g1" \
		-DCMAKE_CXX_FLAGS_DEBUG="-g1" \
		-DCMAKE_MAKE_PROGRAM="$HARMONY_NINJA" \
		"${CMAKE_OPTIMIZATION_ARGS[@]}" \
		-DOHOS_SDK_ROOT="$OHOS_SDK_ROOT" \
		-DOHOS_ARCH="$OHOS_ARCH" \
		-DQT_HOST_PATH="$QT_HOST_DIR" \
		-DQT_DIR="$QT_DIR/lib/cmake/Qt6" \
		-DCMAKE_PREFIX_PATH="$DEPS_DIR;$QT_DIR" \
		-DDESKTOP_APP_OHOS_RUNTIME_LIB_DIR="$RUNTIME_DEPS_DIR/lib" \
		-DDESKTOP_APP_OHOS_PACKAGE_SOURCE_DIR="$HARMONYOS_PACKAGE_DIR" \
		-DDESKTOP_APP_OHOS_DEPLOYMENT_OUTPUT_DIR="$HARMONYOS_BUILD_DIR" \
		-DQT_HARMONYOS_DEPLOYMENT_OUTPUT_DIR="$HARMONYOS_BUILD_DIR" \
		-DDESKTOP_APP_SPECIAL_TARGET=ohos \
		-DDESKTOP_APP_OHOS=ON \
		-DDESKTOP_APP_DISABLE_AUTOUPDATE=ON \
		-DDESKTOP_APP_DISABLE_CRASH_REPORTS=ON \
		-DDESKTOP_APP_DISABLE_LINUX_DESKTOP_INTEGRATION=ON \
		-DDESKTOP_APP_DISABLE_X11_INTEGRATION=ON \
		-DDESKTOP_APP_USE_HUNSPELL_ONLY=ON \
		-DDESKTOP_APP_USE_PACKAGED=OFF \
		-DTDESKTOP_API_TEST=ON \
		"$@"
}

build_telegram() {
	"$HARMONY_CMAKE" --build "$BUILD_DIR" --target "$BUILD_TARGET" --parallel "$BUILD_JOBS"
}

verify_telegram() {
	require_file "$BUILD_DIR/Telegram/libTelegram.so"
}

main() {
	"$SCRIPT_DIR/apply-submodule-patches-harmony.sh"
	log "configure Telegram Desktop for OHOS ($HARMONY_BUILD_OPTIONS_SIGNATURE)"
	log "ninja: $HARMONY_NINJA"
	configure_telegram "$@"
	if [[ "$CONFIGURE_ONLY" != 1 ]]; then
		log "build target $BUILD_TARGET"
		build_telegram
		verify_telegram
	fi
	log "Telegram OHOS build ready in $BUILD_DIR"
}

main "$@"
