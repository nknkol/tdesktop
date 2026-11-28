#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BUILD_ROOT="${BUILD_ROOT:-"$ROOT_DIR/.build"}"
HOST_TOOLS_ROOT="${HOST_TOOLS_ROOT:-"$BUILD_ROOT/build-host-tools/install"}"
BUILD_DIR="${BUILD_DIR:-"$BUILD_ROOT/build-tdesktop-ohos"}"
QT_DIR="${QT_DIR:-"$BUILD_ROOT/build-qt-ohos"}"
RUNTIME_DEPS_DIR="${RUNTIME_DEPS_DIR:-"$BUILD_ROOT/build-runtime-ohos/install"}"
OHOS_SDK_ROOT="${OHOS_SDK_ROOT:-"/storage/Users/currentUser/.harmonybrew/opt/ohos-sdk"}"
HARMONYBREW_ROOT="${HARMONYBREW_ROOT:-"/storage/Users/currentUser/.harmonybrew"}"
SIGN="${SIGN:-1}"
STRIP_MODE="${STRIP_MODE:-all}"
REMOVE_RPATH="${REMOVE_RPATH:-1}"
ALLOW_BREW_RUNTIME_DEPS="${ALLOW_BREW_RUNTIME_DEPS:-0}"
source "$SCRIPT_DIR/host-tools-harmony.sh"
harmony_host_tools_init "$HOST_TOOLS_ROOT"

if [[ -n "${HARMONY_BUILD_DIR:-}" ]]; then
	LIBS_DIR="$HARMONY_BUILD_DIR/entry/libs/arm64-v8a"
	CLEAN_LIBS_DIR="${CLEAN_LIBS_DIR:-0}"
else
	LIBS_DIR="${OUT_DIR:-"$ROOT_DIR/harmonyos/entry/libs/arm64-v8a"}"
	CLEAN_LIBS_DIR="${CLEAN_LIBS_DIR:-1}"
fi

TELEGRAM_SO="$BUILD_DIR/Telegram/libTelegram.so"
LLVM_STRIP="${LLVM_STRIP:-"$OHOS_SDK_ROOT/native/llvm/bin/llvm-strip"}"
LLVM_READELF="${LLVM_READELF:-"$OHOS_SDK_ROOT/native/llvm/bin/llvm-readelf"}"
LLVM_OBJCOPY="${LLVM_OBJCOPY:-"$OHOS_SDK_ROOT/native/llvm/bin/llvm-objcopy"}"
PATCHELF="${PATCHELF:-"$(command -v patchelf 2>/dev/null || true)"}"
SIGN_TOOL="${SIGN_TOOL:-"$(command -v binary-sign-tool-fix 2>/dev/null || true)"}"

require_file() {
	if [[ ! -f "$1" ]]; then
		printf 'missing file: %s\n' "$1" >&2
		exit 1
	fi
}

copy_lib() {
	local source="$1"
	require_file "$source"
	cp -fL "$source" "$LIBS_DIR/"
}

copy_plugin() {
	local path="$1"
	local source="$QT_DIR/$path"
	local target="${path#plugins/}"
	require_file "$source"
	mkdir -p "$LIBS_DIR/$(dirname "$target")"
	cp -fL "$source" "$LIBS_DIR/$target"
}

copy_napi_module() {
	local source="$1"
	require_file "$source"
	cp -fL "$source" "$LIBS_DIR/"
}

copy_runtime_lib() {
	local name="$1"
	local source="$RUNTIME_DEPS_DIR/lib/$name"
	require_file "$source"
	if [[ "$ALLOW_BREW_RUNTIME_DEPS" != 1 && "$source" == "$HARMONYBREW_ROOT"/lib/* ]]; then
		printf 'runtime library must not come from harmonybrew: %s\n' "$source" >&2
		exit 1
	fi
	cp -fL "$source" "$LIBS_DIR/"
}

process_elf() {
	local file="$1"
	if [[ "$REMOVE_RPATH" == 1 && -x "$PATCHELF" ]]; then
		"$PATCHELF" --remove-rpath "$file" >/dev/null 2>&1 || true
	fi
	case "$STRIP_MODE" in
	all)
		"$LLVM_STRIP" --strip-all "$file"
		;;
	debug)
		"$LLVM_STRIP" --strip-debug "$file"
		;;
	none)
		;;
	*)
		printf 'unsupported STRIP_MODE: %s\n' "$STRIP_MODE" >&2
		exit 1
		;;
	esac
	if [[ "$SIGN" == 1 ]]; then
		"$LLVM_OBJCOPY" --remove-section .codesign "$file" "$file"
		local signed="$file.codesign"
		"$SIGN_TOOL" sign -selfSign 1 -inFile "$file" -outFile "$signed"
		mv -f "$signed" "$file"
	fi
}

verify_native_libs() {
	local missing=0
	local path
	for path in \
		libTelegram.so \
		libQt6Core.so \
		libQt6Gui.so \
		libQt6Widgets.so \
		libQt6OpenGL.so \
		libQt6OpenGLWidgets.so \
		libQt6Network.so \
		libQt6Svg.so \
		libqohos.so \
		libc++_shared.so \
		libfontconfig.so.1 \
		libfreetype.so.6 \
		libexpat.so.1 \
		libbz2.so.1.0 \
		libpng16.so.16 \
		libz.so \
		libz.so.1 \
		imageformats/libqgif.so \
		imageformats/libqico.so \
		imageformats/libqjpeg.so \
		imageformats/libqsvg.so \
		imageformats/libqwebp.so \
		iconengines/libqsvgicon.so \
		styles/libqohosstyle.so \
		tls/libqcertonlybackend.so
	do
		if [[ ! -f "$LIBS_DIR/$path" ]]; then
			printf 'missing staged native lib: %s\n' "$path" >&2
			missing=1
		fi
	done
	if [[ -e "$LIBS_DIR/platforms/libqohos.so" ]]; then
		printf 'invalid staged layout: platforms/libqohos.so would double-load libqohos.so\n' >&2
		missing=1
	fi
	if [[ -d "$LIBS_DIR/platforms" ]]; then
		printf 'invalid staged layout: platforms/ directory must not be packaged\n' >&2
		missing=1
	fi
	if [[ -d "$LIBS_DIR/plugins" ]]; then
		printf 'invalid staged layout: plugins/ directory must not be packaged\n' >&2
		missing=1
	fi
	for path in \
		libqgif.so \
		libqico.so \
		libqjpeg.so \
		libqsvg.so \
		libqwebp.so \
		libqsvgicon.so \
		libqohosstyle.so \
		libqcertonlybackend.so
	do
		if [[ -e "$LIBS_DIR/$path" ]]; then
			printf 'invalid staged layout: plugin copied to root: %s\n' "$path" >&2
			missing=1
		fi
	done
	if [[ "$missing" != 0 ]]; then
		exit 1
	fi
	while IFS= read -r file; do
		if "$LLVM_READELF" -d "$file" | grep -qE 'RPATH|RUNPATH'; then
			printf 'invalid staged native lib: RPATH/RUNPATH remains in %s\n' "${file#"$LIBS_DIR/"}" >&2
			missing=1
		fi
	done < <(find "$LIBS_DIR" -type f \( -name '*.so' -o -name '*.so.*' \) | sort)
	if [[ "$missing" != 0 ]]; then
		exit 1
	fi
}

require_file "$TELEGRAM_SO"
require_file "$LLVM_STRIP"
require_file "$LLVM_READELF"
require_file "$LLVM_OBJCOPY"
if [[ "$SIGN" == 1 ]]; then
	require_file "$SIGN_TOOL"
fi

mkdir -p "$LIBS_DIR"
if [[ "$CLEAN_LIBS_DIR" == 1 ]]; then
	find "$LIBS_DIR" -mindepth 1 -type f -delete >/dev/null
fi
if [[ -d "$LIBS_DIR/plugins" ]]; then
	find "$LIBS_DIR/plugins" -type f -delete >/dev/null
	find "$LIBS_DIR/plugins" -depth -type d -empty -delete >/dev/null
fi
rm -f "$LIBS_DIR/platforms/libqohos.so"
rmdir "$LIBS_DIR/platforms" >/dev/null 2>&1 || true
rm -f \
	"$LIBS_DIR/libqgif.so" \
	"$LIBS_DIR/libqico.so" \
	"$LIBS_DIR/libqjpeg.so" \
	"$LIBS_DIR/libqsvg.so" \
	"$LIBS_DIR/libqwebp.so" \
	"$LIBS_DIR/libqsvgicon.so" \
	"$LIBS_DIR/libqohosstyle.so" \
	"$LIBS_DIR/libqcertonlybackend.so"

copy_lib "$TELEGRAM_SO"

for name in \
	libQt6Core.so \
	libQt6Gui.so \
	libQt6Widgets.so \
	libQt6OpenGL.so \
	libQt6OpenGLWidgets.so \
	libQt6Network.so \
	libQt6Svg.so
do
	copy_lib "$QT_DIR/lib/$name"
done

for path in \
	plugins/styles/libqohosstyle.so \
	plugins/iconengines/libqsvgicon.so \
	plugins/imageformats/libqgif.so \
	plugins/imageformats/libqico.so \
	plugins/imageformats/libqjpeg.so \
	plugins/imageformats/libqsvg.so \
	plugins/imageformats/libqwebp.so \
	plugins/tls/libqcertonlybackend.so
do
	copy_plugin "$path"
done

copy_napi_module "$QT_DIR/plugins/platforms/libqohos.so"

copy_lib "$OHOS_SDK_ROOT/native/llvm/lib/aarch64-linux-ohos/libc++_shared.so"

for name in \
	libfontconfig.so.1 \
	libfreetype.so.6 \
	libexpat.so.1 \
	libbz2.so.1.0 \
	libpng16.so.16 \
	libz.so \
	libz.so.1
do
	copy_runtime_lib "$name"
done
if [[ -f "$RUNTIME_DEPS_DIR/lib/libintl.so.8" ]]; then
	copy_runtime_lib libintl.so.8
fi

while IFS= read -r -d '' file; do
	process_elf "$file"
done < <(find "$LIBS_DIR" -type f \( -name '*.so' -o -name '*.so.*' \) -print0)

verify_native_libs

{
	printf 'Native libs directory: %s\n' "$LIBS_DIR"
	printf '\nFiles:\n'
	find "$LIBS_DIR" -type f -printf '%P\n' | sort
	printf '\nDT_NEEDED:\n'
	while IFS= read -r file; do
		printf '\n== %s ==\n' "${file#"$LIBS_DIR/"}"
		"$LLVM_READELF" -d "$file" | grep -E 'NEEDED|RPATH|RUNPATH' || true
	done < <(find "$LIBS_DIR" -type f \( -name '*.so' -o -name '*.so.*' \) | sort)
} > "$LIBS_DIR/native-libs.txt"

printf 'Prepared Telegram Harmony native libs in %s\n' "$LIBS_DIR"
printf 'Manifest: %s\n' "$LIBS_DIR/native-libs.txt"
