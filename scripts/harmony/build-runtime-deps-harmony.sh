#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BUILD_ROOT="${BUILD_ROOT:-"$ROOT_DIR/.build"}"
HOST_TOOLS_ROOT="${HOST_TOOLS_ROOT:-"$BUILD_ROOT/build-host-tools/install"}"
RUNTIME_ROOT="${RUNTIME_ROOT:-"$BUILD_ROOT/build-runtime-ohos"}"
SRC_DIR="${SRC_DIR:-"$RUNTIME_ROOT/src"}"
BUILD_DIR="${BUILD_DIR:-"$RUNTIME_ROOT/build"}"
INSTALL_DIR="${INSTALL_DIR:-"$RUNTIME_ROOT/install"}"
DIST_DIR="${DIST_DIR:-"$RUNTIME_ROOT/distfiles"}"
OHOS_SDK_ROOT="${OHOS_SDK_ROOT:-"/storage/Users/currentUser/.harmonybrew/opt/ohos-sdk"}"
OHOS_ARCH="${OHOS_ARCH:-arm64-v8a}"
BUILD_JOBS="${BUILD_JOBS:-$(nproc 2>/dev/null || echo 4)}"
CLEAN="${CLEAN:-0}"
FORCE="${FORCE:-0}"
SIGN="${SIGN:-1}"
POSTPROCESS_RUNTIME_ELFS="${POSTPROCESS_RUNTIME_ELFS:-1}"

ZLIB_VERSION="${ZLIB_VERSION:-1.3.1}"
BZIP2_VERSION="${BZIP2_VERSION:-1.0.8}"
LIBPNG_VERSION="${LIBPNG_VERSION:-1.6.58}"
EXPAT_VERSION="${EXPAT_VERSION:-2.8.2}"
FREETYPE_VERSION="${FREETYPE_VERSION:-2.14.3}"
FONTCONFIG_VERSION="${FONTCONFIG_VERSION:-2.17.1}"

source "$SCRIPT_DIR/host-tools-harmony.sh"
harmony_host_tools_init "$HOST_TOOLS_ROOT"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

source "$SCRIPT_DIR/build-options-harmony.sh"
setup_harmony_build_options Release

require_file() {
	if [[ ! -f "$1" ]]; then
		die "missing file: $1"
	fi
}

require_cmd() {
	command -v "$1" >/dev/null 2>&1 || die "missing command: $1"
}

find_host_tool() {
	local name="$1"
	local brew_name="${2:-$name}"
	if command -v "$name" >/dev/null 2>&1; then
		command -v "$name"
		return
	fi
	if command -v brew >/dev/null 2>&1; then
		local prefix
		prefix="$(brew --prefix "$brew_name" 2>/dev/null || true)"
		if [[ -n "$prefix" && -x "$prefix/bin/$name" ]]; then
			printf '%s\n' "$prefix/bin/$name"
			return
		fi
	fi
	return 1
}

setup_toolchain() {
	require_cmd cmake
	require_cmd ninja
	require_cmd curl
	require_cmd tar
	require_cmd make
	require_cmd pkg-config
	require_cmd perl
	MESON_BIN="${MESON_BIN:-"$(find_host_tool meson meson || true)"}"

	TOOLCHAIN_FILE="$OHOS_SDK_ROOT/native/build/cmake/ohos.toolchain.cmake"
	require_file "$TOOLCHAIN_FILE"

	case "$OHOS_ARCH" in
	arm64-v8a)
		OHOS_TARGET="aarch64-linux-ohos"
		;;
	x86_64)
		OHOS_TARGET="x86_64-linux-ohos"
		;;
	*)
		die "unsupported OHOS_ARCH: $OHOS_ARCH"
		;;
	esac

	OHOS_LLVM="$OHOS_SDK_ROOT/native/llvm/bin"
	OHOS_SYSROOT="$OHOS_SDK_ROOT/native/sysroot"
	LLVM_OBJCOPY="${LLVM_OBJCOPY:-"$OHOS_LLVM/llvm-objcopy"}"
	PATCHELF="${PATCHELF:-"$(command -v patchelf 2>/dev/null || true)"}"
	SIGN_TOOL="${SIGN_TOOL:-"$(command -v binary-sign-tool-fix 2>/dev/null || true)"}"
	CC="$OHOS_LLVM/clang --target=$OHOS_TARGET --sysroot=$OHOS_SYSROOT"
	CXX="$OHOS_LLVM/clang++ --target=$OHOS_TARGET --sysroot=$OHOS_SYSROOT"
	AR="$OHOS_LLVM/llvm-ar"
	RANLIB="$OHOS_LLVM/llvm-ranlib"
	STRIP="$OHOS_LLVM/llvm-strip"
	LD="$OHOS_LLVM/ld.lld"
	NM="$OHOS_LLVM/llvm-nm"
	OBJDUMP="$OHOS_LLVM/llvm-objdump"
	export CC CXX AR RANLIB STRIP LD NM OBJDUMP
	export PKG_CONFIG_LIBDIR="$INSTALL_DIR/lib/pkgconfig:$INSTALL_DIR/share/pkgconfig"
	export PKG_CONFIG_PATH="$INSTALL_DIR/lib/pkgconfig:$INSTALL_DIR/share/pkgconfig"
	if [[ -n "$OPT_FLAG" ]]; then
		export CFLAGS="${CFLAGS:-"-fPIC"} $OPT_FLAG"
		export CXXFLAGS="${CXXFLAGS:-"-fPIC"} $OPT_FLAG"
	else
		export CFLAGS="${CFLAGS:-"-fPIC -O2"}"
		export CXXFLAGS="${CXXFLAGS:-"-fPIC -O2"}"
	fi
	export CPPFLAGS="${CPPFLAGS:-"-I$INSTALL_DIR/include"}"
	export LDFLAGS="${LDFLAGS:-"-L$INSTALL_DIR/lib"}"

	mkdir -p "$SRC_DIR" "$BUILD_DIR" "$INSTALL_DIR" "$DIST_DIR"
	if [[ "$CLEAN" == 1 ]]; then
		rm -rf "$BUILD_DIR" "$INSTALL_DIR"
		mkdir -p "$BUILD_DIR" "$INSTALL_DIR"
	fi

	log "runtime prefix: $INSTALL_DIR"
	log "host tools:     $HOST_TOOLS_ROOT/bin then PATH"
	log "target:         $OHOS_TARGET"
	log "build options:  $HARMONY_BUILD_OPTIONS_SIGNATURE"
}

set_origin_runpath() {
	local path="$1"
	local target
	require_file "$path"
	if [[ "$POSTPROCESS_RUNTIME_ELFS" != 1 ]]; then
		return
	fi
	if [[ -z "$PATCHELF" || ! -x "$PATCHELF" ]]; then
		die "missing host tool patchelf"
	fi
	require_file "$LLVM_OBJCOPY"
	target="$(realpath "$path")"
	"$LLVM_OBJCOPY" --remove-section .codesign "$target" "$target"
	"$PATCHELF" --set-rpath '$ORIGIN' "$target"
	if [[ "$SIGN" == 1 ]]; then
		if [[ -z "$SIGN_TOOL" || ! -x "$SIGN_TOOL" ]]; then
			die "missing host tool binary-sign-tool-fix"
		fi
		local signed="$target.codesign"
		"$SIGN_TOOL" sign -selfSign 1 -inFile "$target" -outFile "$signed"
		mv -f "$signed" "$target"
	fi
}

postprocess_runtime_deps() {
	set_origin_runpath "$INSTALL_DIR/lib/libfontconfig.so.1"
	set_origin_runpath "$INSTALL_DIR/lib/libfreetype.so.6"
	set_origin_runpath "$INSTALL_DIR/lib/libpng16.so.16"
}

download() {
	local url="$1"
	local output="$2"
	if [[ -f "$output" ]]; then
		return
	fi
	log "download ${output##*/}"
	curl -L --fail --retry 3 -o "$output" "$url"
}

download_any() {
	local output="$1"
	shift
	local url
	if [[ -f "$output" ]]; then
		return
	fi
	for url in "$@"; do
		log "download ${output##*/}"
		if curl -L --fail --retry 3 -o "$output" "$url"; then
			return
		fi
		rm -f "$output"
	done
	die "failed to download ${output##*/}"
}

extract() {
	local archive="$1"
	local source="$2"
	if [[ -d "$source" ]]; then
		return
	fi
	mkdir -p "$source"
	tar -xf "$archive" -C "$source" --strip-components=1
}

cmake_build_install() {
	local name="$1"
	local source="$2"
	local build="$3"
	shift 3
	if [[ "$FORCE" == 1 ]]; then
		rm -rf "$build"
	fi
	cmake -S "$source" -B "$build" -G Ninja \
		-DCMAKE_MAKE_PROGRAM="$HARMONY_NINJA" \
		-DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" \
		-DOHOS_ARCH="$OHOS_ARCH" \
		-DOHOS_STL=c++_shared \
		-DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
		"${CMAKE_OPTIMIZATION_ARGS[@]}" \
		-DCMAKE_INSTALL_PREFIX="$INSTALL_DIR" \
		-DCMAKE_PREFIX_PATH="$INSTALL_DIR" \
		-DCMAKE_POSITION_INDEPENDENT_CODE=ON \
		-DBUILD_SHARED_LIBS=ON \
		"$@"
	cmake --build "$build" --target install --parallel "$BUILD_JOBS"
	log "$name ready"
}

build_zlib() {
	local source="$SRC_DIR/zlib-$ZLIB_VERSION"
	local archive="$DIST_DIR/zlib-$ZLIB_VERSION.tar.gz"
	download "https://zlib.net/fossils/zlib-$ZLIB_VERSION.tar.gz" "$archive"
	extract "$archive" "$source"
	cmake_build_install zlib "$source" "$BUILD_DIR/zlib" \
		-DZLIB_BUILD_EXAMPLES=OFF
	mkdir -p "$INSTALL_DIR/lib/pkgconfig"
	if [[ -f "$INSTALL_DIR/share/pkgconfig/zlib.pc" ]]; then
		cp -f "$INSTALL_DIR/share/pkgconfig/zlib.pc" "$INSTALL_DIR/lib/pkgconfig/"
	fi
}

build_bzip2() {
	local source="$SRC_DIR/bzip2-$BZIP2_VERSION"
	local archive="$DIST_DIR/bzip2-$BZIP2_VERSION.tar.gz"
	download "https://sourceware.org/pub/bzip2/bzip2-$BZIP2_VERSION.tar.gz" "$archive"
	extract "$archive" "$source"
	if [[ "$FORCE" == 1 ]]; then
		make -C "$source" clean >/dev/null 2>&1 || true
	fi
	make -C "$source" -f Makefile-libbz2_so \
		CC="$CC" \
		AR="$AR" \
		RANLIB="$RANLIB" \
		CFLAGS="$CFLAGS -D_FILE_OFFSET_BITS=64" \
		-j"$BUILD_JOBS"
	mkdir -p "$INSTALL_DIR/include" "$INSTALL_DIR/lib"
	cp -f "$source/bzlib.h" "$INSTALL_DIR/include/"
	cp -fL "$source/libbz2.so.$BZIP2_VERSION" "$INSTALL_DIR/lib/"
	ln -sf "libbz2.so.$BZIP2_VERSION" "$INSTALL_DIR/lib/libbz2.so.1.0"
	ln -sf "libbz2.so.$BZIP2_VERSION" "$INSTALL_DIR/lib/libbz2.so.1"
	ln -sf "libbz2.so.$BZIP2_VERSION" "$INSTALL_DIR/lib/libbz2.so"
	mkdir -p "$INSTALL_DIR/lib/pkgconfig"
	{
		printf 'prefix=%s\n' "$INSTALL_DIR"
		printf 'exec_prefix=${prefix}\n'
		printf 'libdir=${prefix}/lib\n'
		printf 'includedir=${prefix}/include\n'
		printf '\n'
		printf 'Name: bzip2\n'
		printf 'Description: bzip2 compression library\n'
		printf 'Version: %s\n' "$BZIP2_VERSION"
		printf 'Libs: -L${libdir} -lbz2\n'
		printf 'Cflags: -I${includedir}\n'
	} > "$INSTALL_DIR/lib/pkgconfig/bzip2.pc"
	log "bzip2 ready"
}

build_libpng() {
	local source="$SRC_DIR/libpng-$LIBPNG_VERSION"
	local archive="$DIST_DIR/libpng-$LIBPNG_VERSION.tar.xz"
	download "https://download.sourceforge.net/libpng/libpng-$LIBPNG_VERSION.tar.xz" "$archive"
	extract "$archive" "$source"
	cmake_build_install libpng "$source" "$BUILD_DIR/libpng" \
		-DPNG_SHARED=ON \
		-DPNG_STATIC=OFF \
		-DPNG_TESTS=OFF
}

build_expat() {
	local source="$SRC_DIR/expat-$EXPAT_VERSION"
	local archive="$DIST_DIR/expat-$EXPAT_VERSION.tar.xz"
	local tag="R_${EXPAT_VERSION//./_}"
	download "https://github.com/libexpat/libexpat/releases/download/$tag/expat-$EXPAT_VERSION.tar.xz" "$archive"
	extract "$archive" "$source"
	cmake_build_install expat "$source" "$BUILD_DIR/expat" \
		-DEXPAT_SHARED_LIBS=ON \
		-DEXPAT_BUILD_TOOLS=OFF \
		-DEXPAT_BUILD_EXAMPLES=OFF \
		-DEXPAT_BUILD_TESTS=OFF \
		-DEXPAT_BUILD_DOCS=OFF
}

build_freetype() {
	local source="$SRC_DIR/freetype-$FREETYPE_VERSION"
	local archive="$DIST_DIR/freetype-$FREETYPE_VERSION.tar.xz"
	download "https://download.savannah.gnu.org/releases/freetype/freetype-$FREETYPE_VERSION.tar.xz" "$archive"
	extract "$archive" "$source"
	cmake_build_install freetype "$source" "$BUILD_DIR/freetype" \
		-DZLIB_LIBRARY="$INSTALL_DIR/lib/libz.so" \
		-DZLIB_INCLUDE_DIR="$INSTALL_DIR/include" \
		-DPNG_LIBRARY="$INSTALL_DIR/lib/libpng16.so" \
		-DPNG_PNG_INCLUDE_DIR="$INSTALL_DIR/include/libpng16" \
		-DBZIP2_LIBRARIES="$INSTALL_DIR/lib/libbz2.so" \
		-DBZIP2_INCLUDE_DIR="$INSTALL_DIR/include" \
		-DFT_DISABLE_ZLIB=OFF \
		-DFT_DISABLE_BZIP2=ON \
		-DFT_DISABLE_PNG=OFF \
		-DFT_DISABLE_HARFBUZZ=ON \
		-DFT_DISABLE_BROTLI=ON
}

build_fontconfig() {
	local source="$SRC_DIR/fontconfig-$FONTCONFIG_VERSION"
	local archive="$DIST_DIR/fontconfig-$FONTCONFIG_VERSION.tar.xz"
	local build="$BUILD_DIR/fontconfig"
	local cross="$BUILD_DIR/fontconfig-cross.ini"
	download_any "$archive" \
		"https://gitlab.freedesktop.org/api/v4/projects/890/packages/generic/fontconfig/$FONTCONFIG_VERSION/fontconfig-$FONTCONFIG_VERSION.tar.xz" \
		"https://ftp2.osuosl.org/pub/blfs/conglomeration/fontconfig/fontconfig-$FONTCONFIG_VERSION.tar.xz"
	extract "$archive" "$source"
	if [[ -z "$MESON_BIN" || ! -x "$MESON_BIN" ]]; then
		die "missing host tool meson: brew install meson 或设置 MESON_BIN"
	fi
	if [[ "$FORCE" == 1 ]]; then
		rm -rf "$build"
	fi
	mkdir -p "$BUILD_DIR"
	{
		local optimization_arg=""
		if [[ -n "$OPT_FLAG" ]]; then
			optimization_arg=", '$OPT_FLAG'"
		fi
		printf '[binaries]\n'
		printf "c = ['%s', '--target=%s', '--sysroot=%s']\n" "$OHOS_LLVM/clang" "$OHOS_TARGET" "$OHOS_SYSROOT"
		printf "cpp = ['%s', '--target=%s', '--sysroot=%s']\n" "$OHOS_LLVM/clang++" "$OHOS_TARGET" "$OHOS_SYSROOT"
		printf "ar = '%s'\n" "$AR"
		printf "strip = '%s'\n" "$STRIP"
		printf "pkg-config = '%s'\n" "$(command -v pkg-config)"
		printf '\n[host_machine]\n'
		printf "system = 'linux'\n"
		printf "cpu_family = 'aarch64'\n"
		printf "cpu = 'aarch64'\n"
		printf "endian = 'little'\n"
		printf '\n[properties]\n'
		printf "pkg_config_libdir = ['%s/lib/pkgconfig', '%s/share/pkgconfig']\n" "$INSTALL_DIR" "$INSTALL_DIR"
		printf '\n[built-in options]\n'
		printf "c_args = ['-fPIC', '-I%s/include', '-I%s/include/freetype2'%s]\n" \
			"$INSTALL_DIR" "$INSTALL_DIR" "$optimization_arg"
		printf "c_link_args = ['-L%s/lib']\n" "$INSTALL_DIR"
		printf "pkg_config_path = ['%s/lib/pkgconfig', '%s/share/pkgconfig']\n" "$INSTALL_DIR" "$INSTALL_DIR"
	} > "$cross"
	PKG_CONFIG_LIBDIR="$PKG_CONFIG_LIBDIR" \
	PKG_CONFIG_PATH="$PKG_CONFIG_PATH" \
	"$MESON_BIN" setup "$build" "$source" \
		--cross-file "$cross" \
		--prefix "$INSTALL_DIR" \
		--buildtype "$MESON_BUILD_TYPE" \
		--default-library shared \
		-Dnls=disabled \
		-Diconv=disabled \
		-Dxml-backend=expat \
		-Dfontations=disabled \
		-Dtools=disabled \
		-Dtests=disabled \
		-Ddoc=disabled \
		-Dcache-build=disabled \
		-Ddefault-fonts-dirs=/system/fonts \
		-Dadditional-fonts-dirs=no
	"$MESON_BIN" compile -C "$build" -j "$BUILD_JOBS"
	"$MESON_BIN" install -C "$build"
	log "fontconfig ready"
}

verify_runtime_deps() {
	local path
	for path in \
		lib/libz.so \
		lib/libz.so.1 \
		lib/libbz2.so.1.0 \
		lib/libpng16.so.16 \
		lib/libexpat.so.1 \
		lib/libfreetype.so.6 \
		lib/libfontconfig.so.1
	do
		require_file "$INSTALL_DIR/$path"
	done
	if [[ -e "$INSTALL_DIR/lib/libintl.so.8" ]]; then
		log "libintl present: $INSTALL_DIR/lib/libintl.so.8"
	else
		log "libintl not built; fontconfig is expected to be configured with --disable-nls"
	fi
	log "runtime deps ready in $INSTALL_DIR"
}

main() {
	setup_toolchain
	build_zlib
	build_bzip2
	build_libpng
	build_expat
	build_freetype
	build_fontconfig
	postprocess_runtime_deps
	verify_runtime_deps
}

main "$@"
