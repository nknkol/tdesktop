#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BUILD_ROOT="${BUILD_ROOT:-"$ROOT_DIR/.build"}"
HOST_TOOLS_ROOT="${HOST_TOOLS_ROOT:-"$BUILD_ROOT/build-host-tools/install"}"
DEPS_ROOT="${DEPS_ROOT:-"$BUILD_ROOT/build-deps-ohos"}"
SRC_DIR="${SRC_DIR:-"$DEPS_ROOT/src"}"
BUILD_DIR="${BUILD_DIR:-"$DEPS_ROOT/build"}"
INSTALL_DIR="${INSTALL_DIR:-"$DEPS_ROOT/install"}"
RUNTIME_DEPS_ROOT="${RUNTIME_DEPS_ROOT:-"$BUILD_ROOT/build-runtime-ohos"}"
OHOS_SDK_ROOT="${OHOS_SDK_ROOT:-"/storage/Users/currentUser/.harmonybrew/opt/ohos-sdk"}"
OHOS_ARCH="${OHOS_ARCH:-arm64-v8a}"
BUILD_JOBS="${BUILD_JOBS:-$(nproc 2>/dev/null || echo 4)}"
BUILD_DEPS="${BUILD_DEPS:-ada opus rnnoise openal openssl openh264 libvpx ffmpeg zlib_minizip boost_regex tde2e tg_owt}"
CLEAN="${CLEAN:-0}"
FORCE="${FORCE:-0}"
source "$SCRIPT_DIR/host-tools-harmony.sh"
harmony_host_tools_init "$HOST_TOOLS_ROOT"

ADA_REPO="${ADA_REPO:-https://github.com/ada-url/ada.git}"
ADA_COMMIT="${ADA_COMMIT:-8d50724a7dea209a05234a445e28f97994b0a5f6}"
OPUS_REPO="${OPUS_REPO:-https://github.com/xiph/opus.git}"
OPUS_COMMIT="${OPUS_COMMIT:-ddbe48383984d56acd9e1ab6a090c54ca6b735a6}"
RNNOISE_REPO="${RNNOISE_REPO:-https://github.com/desktop-app/rnnoise.git}"
RNNOISE_COMMIT="${RNNOISE_COMMIT:-d8ea2b0ec6a88f8a68d6904d75e33b4f09cb2987}"
OPENAL_REPO="${OPENAL_REPO:-https://github.com/kcat/openal-soft.git}"
OPENAL_COMMIT="${OPENAL_COMMIT:-dc7d7054a5b4f3bec1dc23a42fd616a0847af948}"
OPENSSL_REPO="${OPENSSL_REPO:-https://github.com/openssl/openssl.git}"
OPENSSL_COMMIT="${OPENSSL_COMMIT:-98acb6b02839c609ef5b837794e08d906d965335}"
OPENH264_REPO="${OPENH264_REPO:-https://github.com/cisco/openh264.git}"
OPENH264_COMMIT="${OPENH264_COMMIT:-652bdb7719f30b52b08e506645a7322ff1b2cc6f}"
LIBVPX_REPO="${LIBVPX_REPO:-https://github.com/webmproject/libvpx.git}"
LIBVPX_COMMIT="${LIBVPX_COMMIT:-12f3a2ac603e8f10742105519e0cd03c3b8f71dd}"
FFMPEG_REPO="${FFMPEG_REPO:-https://github.com/FFmpeg/FFmpeg.git}"
FFMPEG_COMMIT="${FFMPEG_COMMIT:-e38092ef9395d7049f871ef4d5411eb410e283e0}"
TDE2E_REPO="${TDE2E_REPO:-https://github.com/tdlib/td.git}"
TDE2E_COMMIT="${TDE2E_COMMIT:-51743dfd01dff6179e2d8f7095729caa4e2222e9}"
TG_OWT_REPO="${TG_OWT_REPO:-https://github.com/desktop-app/tg_owt.git}"
TG_OWT_COMMIT="${TG_OWT_COMMIT:-5c5c71258777d0196dbb3a09cc37d2f56ead28ab}"
RUNTIME_ZLIB_VERSION="${RUNTIME_ZLIB_VERSION:-1.3.1}"
BOOST_VERSION="${BOOST_VERSION:-1.90.0}"
BOOST_UNDERSCORE_VERSION="${BOOST_UNDERSCORE_VERSION:-1_90_0}"
BOOST_ARCHIVE_NAME="boost_${BOOST_UNDERSCORE_VERSION}.tar.gz"
BOOST_ARCHIVE_URL="${BOOST_ARCHIVE_URL:-https://archives.boost.io/release/$BOOST_VERSION/source/$BOOST_ARCHIVE_NAME}"
BOOST_REBUILD_B2="${BOOST_REBUILD_B2:-0}"
QT_SRC_ROOT="${QT_SRC_ROOT:-"$ROOT_DIR/third_party/qt"}"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

source "$SCRIPT_DIR/build-options-harmony.sh"
setup_harmony_build_options Release

require_cmd() {
	command -v "$1" >/dev/null 2>&1 || die "missing command: $1"
}

require_file() {
	if [[ ! -f "$1" ]]; then
		die "missing file: $1"
	fi
}

setup_toolchain() {
	require_cmd git
	require_cmd cmake
	require_cmd ninja
	require_cmd make
	require_cmd perl
	TOOLCHAIN_FILE="$OHOS_SDK_ROOT/native/build/cmake/ohos.toolchain.cmake"
	require_file "$TOOLCHAIN_FILE"
	mkdir -p "$SRC_DIR" "$BUILD_DIR" "$INSTALL_DIR"
	if [[ "$CLEAN" == 1 ]]; then
		rm -rf "$BUILD_DIR" "$INSTALL_DIR"
		mkdir -p "$BUILD_DIR" "$INSTALL_DIR"
	fi
	log "dev deps prefix: $INSTALL_DIR"
	log "host tools:      $HOST_TOOLS_ROOT/bin then PATH"
	log "target arch:     $OHOS_ARCH"
	log "deps:            $BUILD_DEPS"
	log "build options:   $HARMONY_BUILD_OPTIONS_SIGNATURE"
}

download_file() {
	local url="$1"
	local output="$2"
	if [[ -f "$output" ]]; then
		return
	fi
	require_cmd curl
	mkdir -p "$(dirname "$output")"
	log "download $(basename "$output")"
	curl -L "$url" -o "$output"
}

checkout_source() {
	local name="$1"
	local repo="$2"
	local commit="$3"
	local source="$SRC_DIR/$name"
	local legacy="$ROOT_DIR/build-deps-ohos/src/$name"
	if [[ ! -d "$source/.git" ]]; then
		if [[ -d "$legacy/.git" ]]; then
			log "clone $name from local legacy source"
			git clone --shared "$legacy" "$source"
		else
			log "clone $name from $repo"
			git clone "$repo" "$source"
		fi
	fi
	if [[ "$(git -C "$source" rev-parse HEAD)" != "$commit" ]]; then
		if [[ -n "$(git -C "$source" status --short)" ]]; then
			die "$source has local changes; cannot checkout $commit"
		fi
		git -C "$source" fetch origin "$commit" >/dev/null 2>&1 || true
		git -C "$source" checkout --detach "$commit"
	fi
}

prepare_boost_source() {
	local source="$SRC_DIR/boost_${BOOST_UNDERSCORE_VERSION}"
	local legacy_archive="$ROOT_DIR/build-deps-ohos/src/$BOOST_ARCHIVE_NAME"
	local archive="$SRC_DIR/$BOOST_ARCHIVE_NAME"
	require_cmd tar
	if [[ -f "$source/boost/version.hpp" ]]; then
		return
	fi
	if [[ -f "$legacy_archive" && ! -f "$archive" ]]; then
		cp -f "$legacy_archive" "$archive"
	fi
	download_file "$BOOST_ARCHIVE_URL" "$archive"
	log "extract $BOOST_ARCHIVE_NAME"
	tar -xf "$archive" -C "$SRC_DIR"
	require_file "$source/bootstrap.sh"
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
		-DCMAKE_POSITION_INDEPENDENT_CODE=ON \
		"$@"
	cmake --build "$build" --target install --parallel "$BUILD_JOBS"
	log "$name ready"
}

build_openssl() {
	checkout_source openssl "$OPENSSL_REPO" "$OPENSSL_COMMIT"
	DEPS_SRC_ROOT="$SRC_DIR" "$SCRIPT_DIR/apply-dependency-patches-harmony.sh" openssl
	local source="$SRC_DIR/openssl"
	local build="$BUILD_DIR/openssl"
	local llvm_bin="$OHOS_SDK_ROOT/native/llvm/bin"
	local sysroot="$OHOS_SDK_ROOT/native/sysroot"
	require_file "$source/Configure"
	require_file "$llvm_bin/clang"
	require_file "$llvm_bin/llvm-ar"
	require_file "$llvm_bin/llvm-ranlib"
	if [[ "$FORCE" == 1 ]]; then
		rm -rf "$build"
	fi
	mkdir -p "$build"
	(
		cd "$build"
		CC="$llvm_bin/clang" \
		AR="$llvm_bin/llvm-ar" \
		RANLIB="$llvm_bin/llvm-ranlib" \
		CFLAGS="--target=aarch64-linux-ohos --sysroot=$sysroot -fPIC${OPT_FLAG:+ $OPT_FLAG}" \
		perl "$source/Configure" linux-aarch64 \
			no-shared \
			no-tests \
			no-apps \
			no-docs \
			--prefix="$INSTALL_DIR" \
			--openssldir="$INSTALL_DIR/ssl"
		make -j"$BUILD_JOBS"
		make install_sw install_ssldirs
	)
	require_file "$INSTALL_DIR/lib/libcrypto.a"
	require_file "$INSTALL_DIR/lib/libssl.a"
	require_file "$INSTALL_DIR/lib/cmake/OpenSSL/OpenSSLConfig.cmake"
	require_file "$INSTALL_DIR/lib/pkgconfig/openssl.pc"
	log "openssl ready"
}

openh264_make() {
	local source="$1"
	local build="$2"
	shift 2
	local llvm_bin="$OHOS_SDK_ROOT/native/llvm/bin"
	local sysroot="$OHOS_SDK_ROOT/native/sysroot"
	make -C "$build" -f "$source/Makefile" \
		OS=linux \
		ARCH=arm64 \
		CC="$llvm_bin/clang" \
		CXX="$llvm_bin/clang++" \
		AR="$llvm_bin/llvm-ar" \
		RANLIB="$llvm_bin/llvm-ranlib" \
		STRIP="$llvm_bin/llvm-strip" \
		CFLAGS="--target=aarch64-linux-ohos --sysroot=$sysroot -fPIC${OPT_FLAG:+ $OPT_FLAG}" \
		CXXFLAGS="--target=aarch64-linux-ohos --sysroot=$sysroot -fPIC${OPT_FLAG:+ $OPT_FLAG}" \
		LDFLAGS="--target=aarch64-linux-ohos --sysroot=$sysroot" \
		STATIC_LDFLAGS="-lc++ -lc++abi" \
		PREFIX="$INSTALL_DIR" \
		V=No \
		"$@"
}

build_openh264() {
	checkout_source openh264 "$OPENH264_REPO" "$OPENH264_COMMIT"
	local source="$SRC_DIR/openh264"
	local build="$BUILD_DIR/openh264"
	require_file "$source/Makefile"
	if [[ "$FORCE" == 1 ]]; then
		rm -rf "$build"
	fi
	mkdir -p "$build"
	openh264_make "$source" "$build" install-static -j"$BUILD_JOBS"
	require_file "$INSTALL_DIR/lib/libopenh264.a"
	require_file "$INSTALL_DIR/include/wels/codec_api.h"
	require_file "$INSTALL_DIR/lib/pkgconfig/openh264.pc"
	log "openh264 ready"
}

build_libvpx() {
	checkout_source libvpx "$LIBVPX_REPO" "$LIBVPX_COMMIT"
	local source="$SRC_DIR/libvpx"
	local build="$BUILD_DIR/libvpx"
	local tmp="$DEPS_ROOT/tmp/libvpx"
	local llvm_bin="$OHOS_SDK_ROOT/native/llvm/bin"
	local sysroot="$OHOS_SDK_ROOT/native/sysroot"
	require_file "$source/configure"
	if [[ "$FORCE" == 1 ]]; then
		rm -rf "$build" "$tmp"
	fi
	mkdir -p "$build" "$tmp"
	(
		cd "$build"
		TMPDIR="$tmp" \
		CC="$llvm_bin/clang" \
		CXX="$llvm_bin/clang++" \
		AR="$llvm_bin/llvm-ar" \
		LD="$llvm_bin/clang++" \
		AS="$llvm_bin/clang -c" \
		STRIP="$llvm_bin/llvm-strip" \
		NM="$llvm_bin/llvm-nm" \
		CFLAGS="--target=aarch64-linux-ohos --sysroot=$sysroot -fPIC -fno-lto${OPT_FLAG:+ $OPT_FLAG}" \
		CXXFLAGS="--target=aarch64-linux-ohos --sysroot=$sysroot -fPIC -fno-lto${OPT_FLAG:+ $OPT_FLAG}" \
		LDFLAGS="--target=aarch64-linux-ohos --sysroot=$sysroot" \
		"$source/configure" \
			--prefix="$INSTALL_DIR" \
			--target=arm64-linux-gcc \
			--disable-examples \
			--disable-unit-tests \
			--disable-tools \
			--disable-docs \
			--enable-vp8 \
			--enable-vp9 \
			--enable-webm-io \
			--size-limit=4096x4096 \
			--disable-shared \
			--enable-static
		make -j"$BUILD_JOBS"
		make install
	)
	require_file "$INSTALL_DIR/lib/libvpx.a"
	require_file "$INSTALL_DIR/include/vpx/vpx_codec.h"
	require_file "$INSTALL_DIR/lib/pkgconfig/vpx.pc"
	log "libvpx ready"
}

build_ffmpeg() {
	checkout_source FFmpeg "$FFMPEG_REPO" "$FFMPEG_COMMIT"
	local source="$SRC_DIR/FFmpeg"
	local build="$BUILD_DIR/ffmpeg"
	local tmp="$DEPS_ROOT/tmp/ffmpeg"
	local llvm_bin="$OHOS_SDK_ROOT/native/llvm/bin"
	local sysroot="$OHOS_SDK_ROOT/native/sysroot"
	require_cmd pkg-config
	require_file "$source/configure"
	require_file "$INSTALL_DIR/lib/libopenh264.a"
	require_file "$INSTALL_DIR/lib/libopus.a"
	require_file "$INSTALL_DIR/lib/libvpx.a"
	if [[ "$FORCE" == 1 ]]; then
		rm -rf "$build" "$tmp"
		rm -f "$INSTALL_DIR"/lib/libavcodec.a \
			"$INSTALL_DIR"/lib/libavdevice.a \
			"$INSTALL_DIR"/lib/libavfilter.a \
			"$INSTALL_DIR"/lib/libavformat.a \
			"$INSTALL_DIR"/lib/libavutil.a \
			"$INSTALL_DIR"/lib/libswresample.a \
			"$INSTALL_DIR"/lib/libswscale.a
		rm -f "$INSTALL_DIR"/lib/pkgconfig/libavcodec.pc \
			"$INSTALL_DIR"/lib/pkgconfig/libavdevice.pc \
			"$INSTALL_DIR"/lib/pkgconfig/libavfilter.pc \
			"$INSTALL_DIR"/lib/pkgconfig/libavformat.pc \
			"$INSTALL_DIR"/lib/pkgconfig/libavutil.pc \
			"$INSTALL_DIR"/lib/pkgconfig/libswresample.pc \
			"$INSTALL_DIR"/lib/pkgconfig/libswscale.pc
	fi
	mkdir -p "$build" "$tmp"
	(
		cd "$build"
		TMPDIR="$tmp" \
		PKG_CONFIG_PATH="$INSTALL_DIR/lib/pkgconfig" \
		"$source/configure" \
			--prefix="$INSTALL_DIR" \
			--enable-cross-compile \
			--target-os=linux \
			--arch=aarch64 \
			--cc="$llvm_bin/clang" \
			--cxx="$llvm_bin/clang++" \
			--ar="$llvm_bin/llvm-ar" \
			--ranlib="$llvm_bin/llvm-ranlib" \
			--strip="$llvm_bin/llvm-strip" \
			--pkg-config="$(command -v pkg-config)" \
			--pkg-config-flags=--static \
			--extra-cflags="--target=aarch64-linux-ohos --sysroot=$sysroot -fPIC -DCONFIG_SAFE_BITSTREAM_READER=1 -I$INSTALL_DIR/include${OPT_FLAG:+ $OPT_FLAG}" \
			--extra-cxxflags="--target=aarch64-linux-ohos --sysroot=$sysroot -fPIC -DCONFIG_SAFE_BITSTREAM_READER=1 -I$INSTALL_DIR/include${OPT_FLAG:+ $OPT_FLAG}" \
			--extra-ldflags="--target=aarch64-linux-ohos --sysroot=$sysroot -L$INSTALL_DIR/lib" \
			--enable-static \
			--disable-shared \
			--disable-debug \
			--disable-programs \
			--disable-doc \
			--disable-network \
			--disable-autodetect \
			--disable-everything \
			--disable-asm \
			--enable-protocol=file \
			--enable-libopenh264 \
			--enable-libopus \
			--enable-libvpx \
			--enable-decoder=aac \
			--enable-decoder=aac_fixed \
			--enable-decoder=aac_latm \
			--enable-decoder=ac3 \
			--enable-decoder=alac \
			--enable-decoder=eac3 \
			--enable-decoder=flac \
			--enable-decoder=gif \
			--enable-decoder=h264 \
			--enable-decoder=hevc \
			--enable-decoder=libvpx_vp8 \
			--enable-decoder=libvpx_vp9 \
			--enable-decoder=mp1 \
			--enable-decoder=mp1float \
			--enable-decoder=mp2 \
			--enable-decoder=mp2float \
			--enable-decoder=mp3 \
			--enable-decoder=mp3adu \
			--enable-decoder=mp3adufloat \
			--enable-decoder=mp3float \
			--enable-decoder=mp3on4 \
			--enable-decoder=mp3on4float \
			--enable-decoder=mpeg4 \
			--enable-decoder=msmpeg4v2 \
			--enable-decoder=msmpeg4v3 \
			--enable-decoder=opus \
			--enable-decoder=pcm_alaw \
			--enable-decoder=pcm_f32be \
			--enable-decoder=pcm_f32le \
			--enable-decoder=pcm_f64be \
			--enable-decoder=pcm_f64le \
			--enable-decoder=pcm_mulaw \
			--enable-decoder=pcm_s16be \
			--enable-decoder=pcm_s16be_planar \
			--enable-decoder=pcm_s16le \
			--enable-decoder=pcm_s16le_planar \
			--enable-decoder=pcm_s24be \
			--enable-decoder=pcm_s24le \
			--enable-decoder=pcm_s32be \
			--enable-decoder=pcm_s32le \
			--enable-decoder=pcm_s8 \
			--enable-decoder=pcm_u8 \
			--enable-decoder=vorbis \
			--enable-decoder=vp8 \
			--enable-decoder=wavpack \
			--enable-decoder=wmav1 \
			--enable-decoder=wmav2 \
			--enable-encoder=aac \
			--enable-encoder=libopus \
			--enable-encoder=libopenh264 \
			--enable-encoder=pcm_s16le \
			--enable-filter=atempo \
			--enable-parser=aac \
			--enable-parser=aac_latm \
			--enable-parser=flac \
			--enable-parser=gif \
			--enable-parser=h264 \
			--enable-parser=hevc \
			--enable-parser=mpeg4video \
			--enable-parser=mpegaudio \
			--enable-parser=opus \
			--enable-parser=vorbis \
			--enable-demuxer=aac \
			--enable-demuxer=flac \
			--enable-demuxer=gif \
			--enable-demuxer=h264 \
			--enable-demuxer=hevc \
			--enable-demuxer=matroska \
			--enable-demuxer=m4v \
			--enable-demuxer=mov \
			--enable-demuxer=mp3 \
			--enable-demuxer=ogg \
			--enable-demuxer=wav \
			--enable-muxer=mp4 \
			--enable-muxer=ogg \
			--enable-muxer=opus \
			--enable-muxer=wav
		make -j"$BUILD_JOBS"
		make install
	)
	require_file "$INSTALL_DIR/lib/libavcodec.a"
	require_file "$INSTALL_DIR/lib/libavfilter.a"
	require_file "$INSTALL_DIR/lib/libavformat.a"
	require_file "$INSTALL_DIR/lib/libavutil.a"
	require_file "$INSTALL_DIR/lib/libswresample.a"
	require_file "$INSTALL_DIR/lib/libswscale.a"
	require_file "$INSTALL_DIR/lib/pkgconfig/libavcodec.pc"
	log "ffmpeg ready"
}

write_zlib_cmake_config() {
	local cmake_dir="$INSTALL_DIR/lib/cmake/zlib"
	mkdir -p "$cmake_dir"
	{
		printf '%s\n' 'set(_ZLIB_supported_components "static")'
		printf '\n'
		printf '%s\n' 'if(ZLIB_FIND_COMPONENTS)'
		printf '%s\n' '    foreach(_comp ${ZLIB_FIND_COMPONENTS})'
		printf '%s\n' '        if(NOT _comp IN_LIST _ZLIB_supported_components)'
		printf '%s\n' '            set(ZLIB_FOUND False)'
		printf '%s\n' '            set(ZLIB_NOT_FOUND_MESSAGE "Unsupported component: ${_comp}")'
		printf '%s\n' '        endif()'
		printf '\n'
		printf '%s\n' '        include("${CMAKE_CURRENT_LIST_DIR}/ZLIB-${_comp}.cmake"'
		printf '%s\n' '                OPTIONAL'
		printf '%s\n' '                RESULT_VARIABLE _comp_loaded)'
		printf '\n'
		printf '%s\n' '        if(NOT _comp_loaded)'
		printf '%s\n' '            set(ZLIB_FOUND False)'
		printf '%s\n' '            set(ZLIB_NOT_FOUND_MESSAGE "Component ${_comp} not found.")'
		printf '%s\n' '        else()'
		printf '%s\n' '            set(ZLIB_${_comp}_FOUND TRUE)'
		printf '%s\n' '        endif()'
		printf '%s\n' '    endforeach()'
		printf '%s\n' 'else()'
		printf '%s\n' '    include("${CMAKE_CURRENT_LIST_DIR}/ZLIB-static.cmake" OPTIONAL)'
		printf '%s\n' 'endif()'
		printf '\n'
		printf '%s\n' 'if(TARGET ZLIB::ZLIBSTATIC AND NOT TARGET ZLIB::ZLIB)'
		printf '%s\n' '    add_library(ZLIB::ZLIB STATIC IMPORTED)'
		printf '%s\n' '    get_target_property(_zlib_location ZLIB::ZLIBSTATIC IMPORTED_LOCATION)'
		printf '%s\n' '    get_target_property(_zlib_includes ZLIB::ZLIBSTATIC INTERFACE_INCLUDE_DIRECTORIES)'
		printf '%s\n' '    get_target_property(_zlib_defs ZLIB::ZLIBSTATIC INTERFACE_COMPILE_DEFINITIONS)'
		printf '%s\n' '    set_target_properties(ZLIB::ZLIB PROPERTIES'
		printf '%s\n' '        IMPORTED_LOCATION "${_zlib_location}"'
		printf '%s\n' '        INTERFACE_INCLUDE_DIRECTORIES "${_zlib_includes}"'
		printf '%s\n' '        INTERFACE_COMPILE_DEFINITIONS "${_zlib_defs}")'
		printf '%s\n' '    unset(_zlib_location)'
		printf '%s\n' '    unset(_zlib_includes)'
		printf '%s\n' '    unset(_zlib_defs)'
		printf '%s\n' 'endif()'
	} > "$cmake_dir/ZLIBConfig.cmake"
	{
		printf '%s\n' 'get_filename_component(_IMPORT_PREFIX "${CMAKE_CURRENT_LIST_FILE}" PATH)'
		printf '%s\n' 'get_filename_component(_IMPORT_PREFIX "${_IMPORT_PREFIX}" PATH)'
		printf '%s\n' 'get_filename_component(_IMPORT_PREFIX "${_IMPORT_PREFIX}" PATH)'
		printf '%s\n' 'get_filename_component(_IMPORT_PREFIX "${_IMPORT_PREFIX}" PATH)'
		printf '\n'
		printf '%s\n' 'if(NOT TARGET ZLIB::ZLIBSTATIC)'
		printf '%s\n' '    add_library(ZLIB::ZLIBSTATIC STATIC IMPORTED)'
		printf '%s\n' '    set_target_properties(ZLIB::ZLIBSTATIC PROPERTIES'
		printf '%s\n' '        IMPORTED_LOCATION "${_IMPORT_PREFIX}/lib/libz.a"'
		printf '%s\n' '        INTERFACE_INCLUDE_DIRECTORIES "${_IMPORT_PREFIX}/include"'
		printf '%s\n' '        INTERFACE_COMPILE_DEFINITIONS "_LARGEFILE64_SOURCE=1")'
		printf '%s\n' 'endif()'
		printf '\n'
		printf '%s\n' 'unset(_IMPORT_PREFIX)'
	} > "$cmake_dir/ZLIB-static.cmake"
	{
		printf 'set(PACKAGE_VERSION "%s")\n' "$RUNTIME_ZLIB_VERSION"
		printf '\n'
		printf '%s\n' 'if(NOT PACKAGE_FIND_VERSION)'
		printf '%s\n' '    set(PACKAGE_VERSION_COMPATIBLE 1)'
		printf 'elseif(PACKAGE_FIND_VERSION VERSION_GREATER "%s")\n' "$RUNTIME_ZLIB_VERSION"
		printf '%s\n' '    set(PACKAGE_VERSION_UNSUITABLE 1)'
		printf '%s\n' 'else()'
		printf '%s\n' '    set(PACKAGE_VERSION_COMPATIBLE 1)'
		printf '    if(PACKAGE_FIND_VERSION VERSION_EQUAL "%s")\n' "$RUNTIME_ZLIB_VERSION"
		printf '%s\n' '        set(PACKAGE_VERSION_EXACT 1)'
		printf '%s\n' '    endif()'
		printf '%s\n' 'endif()'
	} > "$cmake_dir/ZLIBConfigVersion.cmake"
}

write_minizip_cmake_project() {
	local source="$1"
	local project_dir="$2"
	mkdir -p "$project_dir"
	{
		printf '%s\n' 'cmake_minimum_required(VERSION 3.16)'
		printf '%s\n' 'project(minizip LANGUAGES C)'
		printf '%s\n' 'include(CMakePackageConfigHelpers)'
		printf 'set(MINIZIP_SOURCE_DIR "%s")\n' "$source"
		printf '%s\n' 'find_package(ZLIB REQUIRED COMPONENTS static CONFIG)'
		printf '%s\n' 'add_library(minizipstatic STATIC'
		printf '%s\n' '    "${MINIZIP_SOURCE_DIR}/ioapi.c"'
		printf '%s\n' '    "${MINIZIP_SOURCE_DIR}/mztools.c"'
		printf '%s\n' '    "${MINIZIP_SOURCE_DIR}/unzip.c"'
		printf '%s\n' '    "${MINIZIP_SOURCE_DIR}/zip.c")'
		printf '%s\n' 'add_library(MINIZIP::minizipstatic ALIAS minizipstatic)'
		printf '%s\n' 'target_include_directories(minizipstatic'
		printf '%s\n' '    PUBLIC'
		printf '%s\n' '        $<BUILD_INTERFACE:${MINIZIP_SOURCE_DIR}>'
		printf '%s\n' '        $<INSTALL_INTERFACE:include>)'
		printf '%s\n' 'target_compile_definitions(minizipstatic'
		printf '%s\n' '    PRIVATE HAVE_UNISTD_H=1 HAVE_HIDDEN'
		printf '%s\n' '    PUBLIC _LARGEFILE64_SOURCE=1)'
		printf '%s\n' 'target_link_libraries(minizipstatic PUBLIC ZLIB::ZLIBSTATIC)'
		printf '%s\n' 'set_target_properties(minizipstatic PROPERTIES'
		printf '%s\n' '    OUTPUT_NAME minizip'
		printf '%s\n' '    EXPORT_NAME minizipstatic)'
		printf '%s\n' 'install(TARGETS minizipstatic'
		printf '%s\n' '    EXPORT minizipStaticExport'
		printf '%s\n' '    ARCHIVE DESTINATION lib)'
		printf '%s\n' 'install(FILES'
		printf '%s\n' '    "${MINIZIP_SOURCE_DIR}/crypt.h"'
		printf '%s\n' '    "${MINIZIP_SOURCE_DIR}/ioapi.h"'
		printf '%s\n' '    "${MINIZIP_SOURCE_DIR}/mztools.h"'
		printf '%s\n' '    "${MINIZIP_SOURCE_DIR}/unzip.h"'
		printf '%s\n' '    "${MINIZIP_SOURCE_DIR}/zip.h"'
		printf '%s\n' '    DESTINATION include)'
		printf '%s\n' 'install(EXPORT minizipStaticExport'
		printf '%s\n' '    FILE minizip-static.cmake'
		printf '%s\n' '    NAMESPACE MINIZIP::'
		printf '%s\n' '    DESTINATION lib/cmake/minizip)'
		printf '%s\n' 'file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/minizipConfig.cmake"'
		printf '%s\n' '    "include(\"${CMAKE_CURRENT_LIST_DIR}/minizip-static.cmake\")\n")'
		printf '%s\n' 'write_basic_package_version_file('
		printf '%s\n' '    "${CMAKE_CURRENT_BINARY_DIR}/minizipConfigVersion.cmake"'
		printf '%s\n' '    VERSION "1.0.0"'
		printf '%s\n' '    COMPATIBILITY AnyNewerVersion)'
		printf '%s\n' 'install(FILES'
		printf '%s\n' '    "${CMAKE_CURRENT_BINARY_DIR}/minizipConfig.cmake"'
		printf '%s\n' '    "${CMAKE_CURRENT_BINARY_DIR}/minizipConfigVersion.cmake"'
		printf '%s\n' '    DESTINATION lib/cmake/minizip)'
	} > "$project_dir/CMakeLists.txt"
}

write_minizip_pkg_config() {
	mkdir -p "$INSTALL_DIR/lib/pkgconfig"
	{
		printf 'prefix=%s\n' "$INSTALL_DIR"
		printf '%s\n' 'exec_prefix=${prefix}'
		printf '%s\n' 'libdir=${exec_prefix}/lib'
		printf '%s\n' 'includedir=${prefix}/include'
		printf '\n'
		printf '%s\n' 'Name: minizip'
		printf '%s\n' 'Description: Minizip zip file manipulation library'
		printf '%s\n' 'Version: 1.0.0'
		printf '%s\n' 'Requires:'
		printf '%s\n' 'Libs: -L${libdir} -lminizip'
		printf '%s\n' 'Libs.private: -lz'
		printf '%s\n' 'Cflags: -I${includedir}'
	} > "$INSTALL_DIR/lib/pkgconfig/minizip.pc"
}

build_zlib_minizip() {
	local zlib_source="$RUNTIME_DEPS_ROOT/src/zlib-$RUNTIME_ZLIB_VERSION"
	local minizip_project="$BUILD_DIR/minizip-project"
	if [[ ! -f "$zlib_source/CMakeLists.txt" ]]; then
		die "missing runtime zlib source: $zlib_source; run ./scripts/harmony/build-runtime-deps-harmony.sh first"
	fi
	cmake_build_install zlib "$zlib_source" "$BUILD_DIR/zlib-dev" \
		-DZLIB_BUILD_EXAMPLES=OFF
	rm -f "$INSTALL_DIR/lib/libz.so" "$INSTALL_DIR/lib/libz.so.1" \
		"$INSTALL_DIR/lib/libz.so.$RUNTIME_ZLIB_VERSION"
	mkdir -p "$INSTALL_DIR/lib/pkgconfig"
	if [[ -f "$INSTALL_DIR/share/pkgconfig/zlib.pc" ]]; then
		cp -f "$INSTALL_DIR/share/pkgconfig/zlib.pc" "$INSTALL_DIR/lib/pkgconfig/"
	fi
	write_zlib_cmake_config
	require_file "$INSTALL_DIR/lib/libz.a"
	require_file "$INSTALL_DIR/include/zlib.h"
	require_file "$INSTALL_DIR/lib/pkgconfig/zlib.pc"
	require_file "$INSTALL_DIR/lib/cmake/zlib/ZLIBConfig.cmake"

	if [[ "$FORCE" == 1 ]]; then
		rm -rf "$minizip_project"
	fi
	write_minizip_cmake_project "$zlib_source/contrib/minizip" "$minizip_project"
	cmake_build_install minizip "$minizip_project" "$BUILD_DIR/minizip" \
		-DZLIB_DIR="$INSTALL_DIR/lib/cmake/zlib" \
		-DCMAKE_PREFIX_PATH="$INSTALL_DIR"
	write_minizip_pkg_config
	require_file "$INSTALL_DIR/lib/libminizip.a"
	require_file "$INSTALL_DIR/include/zip.h"
	require_file "$INSTALL_DIR/include/unzip.h"
	require_file "$INSTALL_DIR/lib/cmake/minizip/minizipConfig.cmake"
	require_file "$INSTALL_DIR/lib/pkgconfig/minizip.pc"
	log "zlib/minizip ready"
}

build_boost_regex() {
	prepare_boost_source
	local source="$SRC_DIR/boost_${BOOST_UNDERSCORE_VERSION}"
	local build="$BUILD_DIR/boost"
	local user_config="$build/user-config.jam"
	local llvm_bin="$OHOS_SDK_ROOT/native/llvm/bin"
	local sysroot="$OHOS_SDK_ROOT/native/sysroot"
	require_file "$llvm_bin/clang++"
	require_file "$llvm_bin/llvm-ar"
	if [[ "$FORCE" == 1 ]]; then
		rm -rf "$build" "$source/bin.v2"
		rm -rf "$INSTALL_DIR/include/boost"
		rm -rf "$INSTALL_DIR/lib/cmake/Boost-$BOOST_VERSION"
		rm -rf "$INSTALL_DIR/lib/cmake/boost_headers-$BOOST_VERSION"
		rm -rf "$INSTALL_DIR/lib/cmake/boost_regex-$BOOST_VERSION"
		rm -f "$INSTALL_DIR/lib/libboost_regex.a"
	fi
	mkdir -p "$build"
	if [[ ! -x "$source/b2" || "$BOOST_REBUILD_B2" == 1 ]]; then
		(
			cd "$source"
			./bootstrap.sh \
				--with-toolset=clang \
				--with-libraries=regex \
				--prefix="$INSTALL_DIR" \
				--libdir="$INSTALL_DIR/lib" \
				--includedir="$INSTALL_DIR/include"
		)
	else
		log "reuse boost b2: $source/b2"
	fi
	{
		printf '%s\n' 'import feature ;'
		printf '%s\n' 'feature.extend target-os : ohos ;'
		printf '\n'
		printf '%s\n' 'using clang : ohos : "'$llvm_bin'/clang++" :'
		printf '%s\n' '    <compileflags>"--target=aarch64-linux-ohos"'
		printf '%s\n' '    <compileflags>"--sysroot='$sysroot'"'
		printf '%s\n' '    <compileflags>"-fPIC"'
		printf '%s\n' '    <compileflags>"-D__MUSL__=1"'
		printf '%s\n' '    <compileflags>"-D_LIBCPP_HAS_NO_C_LOCALE"'
		if [[ -n "$OPT_FLAG" ]]; then
			printf '%s\n' '    <compileflags>"'$OPT_FLAG'"'
		fi
		printf '%s\n' '    <cxxflags>"-std=c++17"'
		printf '%s\n' '    <linkflags>"--target=aarch64-linux-ohos"'
		printf '%s\n' '    <linkflags>"--sysroot='$sysroot'"'
		printf '%s\n' '    <archiver>"'$llvm_bin'/llvm-ar"'
		printf '%s\n' ';'
	} > "$user_config"
	(
		cd "$source"
		./b2 \
			--user-config="$user_config" \
			--build-dir="$build/bin.v2" \
			--prefix="$INSTALL_DIR" \
			--libdir="$INSTALL_DIR/lib" \
			--includedir="$INSTALL_DIR/include" \
			--stagedir="$build/stage" \
			--layout=system \
			--with-regex \
			--disable-icu \
			toolset=clang-ohos \
			target-os=ohos \
			architecture=arm \
			address-model=64 \
			binary-format=elf \
			abi=aapcs \
			variant=release \
			link=static \
			runtime-link=shared \
			threading=multi \
			visibility=hidden \
			cxxstd=17 \
			stage \
			-j"$BUILD_JOBS"
	)
	mkdir -p "$INSTALL_DIR/include" "$INSTALL_DIR/lib"
	cp -R "$source/boost" "$INSTALL_DIR/include/"
	cp -f "$build/stage/lib/libboost_regex.a" "$INSTALL_DIR/lib/"
	require_file "$INSTALL_DIR/lib/libboost_regex.a"
	require_file "$INSTALL_DIR/include/boost/regex.hpp"
	log "boost_regex ready"
}

build_tde2e() {
	checkout_source tde2e "$TDE2E_REPO" "$TDE2E_COMMIT"
	DEPS_SRC_ROOT="$SRC_DIR" "$SCRIPT_DIR/apply-dependency-patches-harmony.sh" tde2e
	local source="$SRC_DIR/tde2e"
	local generate_build="$BUILD_DIR/tde2e-generate"
	if [[ "$FORCE" == 1 ]]; then
		rm -rf "$generate_build"
	fi
	cmake -S "$source" -B "$generate_build" -G Ninja \
		-DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
		"${CMAKE_OPTIMIZATION_ARGS[@]}" \
		-DCMAKE_C_COMPILER="$OHOS_SDK_ROOT/native/llvm/bin/clang" \
		-DCMAKE_CXX_COMPILER="$OHOS_SDK_ROOT/native/llvm/bin/clang++" \
		-DBUILD_TESTING=OFF \
		-DTD_E2E_ONLY=ON \
		-DTD_ENABLE_DOTNET=OFF \
		-DTD_ENABLE_JNI=OFF \
		-DTD_ENABLE_LTO=OFF \
		-DTD_INSTALL_SHARED_LIBRARIES=OFF \
		-DTD_INSTALL_STATIC_LIBRARIES=ON \
		-DTDUTILS_MIME_TYPE=OFF \
		-DOPENSSL_FOUND=1 \
		-DOPENSSL_INCLUDE_DIR="$INSTALL_DIR/include" \
		-DOPENSSL_CRYPTO_LIBRARY="$INSTALL_DIR/lib/libcrypto.a" \
		-DZLIB_FOUND=1 \
		-DZLIB_INCLUDE_DIR="$INSTALL_DIR/include" \
		-DZLIB_LIBRARY="$INSTALL_DIR/lib/libz.a"
	cmake --build "$generate_build" --target tl_generate_common --parallel "$BUILD_JOBS"
	require_file "$source/td/generate/auto/td/telegram/e2e_api.cpp"
	require_file "$source/td/generate/auto/td/telegram/e2e_api.h"
	cmake_build_install tde2e "$SRC_DIR/tde2e" "$BUILD_DIR/tde2e" \
		-DBUILD_TESTING=OFF \
		-DTD_E2E_ONLY=ON \
		-DTD_ENABLE_DOTNET=OFF \
		-DTD_ENABLE_JNI=OFF \
		-DTD_ENABLE_LTO=OFF \
		-DTD_INSTALL_SHARED_LIBRARIES=OFF \
		-DTD_INSTALL_STATIC_LIBRARIES=ON \
		-DTDUTILS_MIME_TYPE=OFF \
		-DOPENSSL_FOUND=1 \
		-DOPENSSL_INCLUDE_DIR="$INSTALL_DIR/include" \
		-DOPENSSL_CRYPTO_LIBRARY="$INSTALL_DIR/lib/libcrypto.a" \
		-DZLIB_FOUND=1 \
		-DZLIB_INCLUDE_DIR="$INSTALL_DIR/include" \
		-DZLIB_LIBRARY="$INSTALL_DIR/lib/libz.a"
	require_file "$INSTALL_DIR/lib/libtde2e.a"
	require_file "$INSTALL_DIR/lib/libtdutils.a"
	require_file "$INSTALL_DIR/lib/cmake/tde2e/tde2eConfig.cmake"
	require_file "$INSTALL_DIR/lib/pkgconfig/tde2e.pc"
	require_file "$INSTALL_DIR/lib/pkgconfig/tdutils.pc"
}

build_tg_owt() {
	checkout_source tg_owt "$TG_OWT_REPO" "$TG_OWT_COMMIT"
	git -C "$SRC_DIR/tg_owt" submodule sync --recursive
	git -C "$SRC_DIR/tg_owt" submodule update --init --recursive --jobs "$BUILD_JOBS"
	DEPS_SRC_ROOT="$SRC_DIR" "$SCRIPT_DIR/apply-dependency-patches-harmony.sh" tg_owt
	local source="$SRC_DIR/tg_owt"
	local build="$BUILD_DIR/tg_owt"
	local jpeg_include="$QT_SRC_ROOT/qtbase/src/3rdparty/libjpeg/src"
	require_file "$INSTALL_DIR/lib/libcrypto.a"
	require_file "$INSTALL_DIR/lib/libssl.a"
	require_file "$INSTALL_DIR/lib/libavcodec.a"
	require_file "$INSTALL_DIR/lib/libavformat.a"
	require_file "$INSTALL_DIR/lib/libavutil.a"
	require_file "$INSTALL_DIR/lib/libswresample.a"
	require_file "$INSTALL_DIR/lib/libswscale.a"
	require_file "$INSTALL_DIR/lib/libopus.a"
	require_file "$INSTALL_DIR/lib/libopenh264.a"
	require_file "$INSTALL_DIR/lib/libvpx.a"
	require_file "$jpeg_include/jpeglib.h"
	if [[ "$FORCE" == 1 ]]; then
		rm -f "$INSTALL_DIR/lib/libtg_owt.a"
		rm -rf "$INSTALL_DIR/lib/cmake/tg_owt" "$INSTALL_DIR/include/tg_owt"
	fi
	cmake_build_install tg_owt "$source" "$build" \
		-DTG_OWT_SPECIAL_TARGET=ohos \
		-DTG_OWT_USE_X11=OFF \
		-DTG_OWT_USE_PIPEWIRE=OFF \
		-DTG_OWT_BUILD_AUDIO_BACKENDS=OFF \
		-DTG_OWT_ARCH_ARMV7_USE_NEON=ON \
		-DTG_OWT_OPENSSL_INCLUDE_PATH="$INSTALL_DIR/include" \
		-DTG_OWT_FFMPEG_INCLUDE_PATH="$INSTALL_DIR/include" \
		-DTG_OWT_OPUS_INCLUDE_PATH="$INSTALL_DIR/include/opus" \
		-DTG_OWT_OPENH264_INCLUDE_PATH="$INSTALL_DIR/include" \
		-DTG_OWT_LIBVPX_INCLUDE_PATH="$INSTALL_DIR/include" \
		-DTG_OWT_LIBJPEG_INCLUDE_PATH="$jpeg_include"
	require_file "$INSTALL_DIR/lib/libtg_owt.a"
	require_file "$INSTALL_DIR/lib/cmake/tg_owt/tg_owtConfig.cmake"
	require_file "$INSTALL_DIR/lib/cmake/tg_owt/tg_owtTargets.cmake"
	require_file "$INSTALL_DIR/include/tg_owt/api/peer_connection_interface.h"
}

build_ada() {
	checkout_source ada "$ADA_REPO" "$ADA_COMMIT"
	DEPS_SRC_ROOT="$SRC_DIR" "$SCRIPT_DIR/apply-dependency-patches-harmony.sh" ada
	cmake_build_install ada "$SRC_DIR/ada" "$BUILD_DIR/ada" \
		-DBUILD_SHARED_LIBS=OFF \
		-DADA_TESTING=OFF \
		-DADA_TOOLS=OFF \
		-DADA_BENCHMARKS=OFF \
		-DADA_INCLUDE_URL_PATTERN=OFF \
		-DADA_USE_SIMDUTF=OFF
	require_file "$INSTALL_DIR/lib/libada.a"
	require_file "$INSTALL_DIR/lib/cmake/ada/ada-config.cmake"
}

build_opus() {
	checkout_source opus "$OPUS_REPO" "$OPUS_COMMIT"
	DEPS_SRC_ROOT="$SRC_DIR" "$SCRIPT_DIR/apply-dependency-patches-harmony.sh" opus
	cmake_build_install opus "$SRC_DIR/opus" "$BUILD_DIR/opus" \
		-DOPUS_BUILD_SHARED_LIBRARY=OFF \
		-DOPUS_BUILD_STATIC_LIBRARY=ON \
		-DOPUS_BUILD_PROGRAMS=OFF \
		-DOPUS_BUILD_TESTING=OFF \
		-DOPUS_CUSTOM_MODES=OFF \
		-DOPUS_PRESUME_NEON=ON \
		-DOPUS_INSTALL_CMAKE_CONFIG_MODULE=ON \
		-DOPUS_INSTALL_PKG_CONFIG_MODULE=ON
	require_file "$INSTALL_DIR/lib/libopus.a"
	require_file "$INSTALL_DIR/lib/cmake/Opus/OpusConfig.cmake"
}

build_rnnoise() {
	checkout_source desktop-rnnoise "$RNNOISE_REPO" "$RNNOISE_COMMIT"
	cmake_build_install rnnoise "$SRC_DIR/desktop-rnnoise" "$BUILD_DIR/rnnoise"
	require_file "$INSTALL_DIR/lib/librnnoise.a"
	require_file "$INSTALL_DIR/lib/cmake/rnnoise/rnnoiseConfig.cmake"
}

build_openal() {
	checkout_source openal-soft "$OPENAL_REPO" "$OPENAL_COMMIT"
	DEPS_SRC_ROOT="$SRC_DIR" "$SCRIPT_DIR/apply-dependency-patches-harmony.sh" openal-soft
	cmake_build_install openal "$SRC_DIR/openal-soft" "$BUILD_DIR/openal-soft" \
		-DLIBTYPE=STATIC \
		-DALSOFT_UTILS=OFF \
		-DALSOFT_EXAMPLES=OFF \
		-DALSOFT_TESTS=OFF \
		-DALSOFT_INSTALL_UTILS=OFF \
		-DALSOFT_INSTALL_EXAMPLES=OFF \
		-DALSOFT_BACKEND_ALSA=OFF \
		-DALSOFT_BACKEND_JACK=OFF \
		-DALSOFT_BACKEND_OSS=OFF \
		-DALSOFT_BACKEND_PIPEWIRE=OFF \
		-DALSOFT_BACKEND_PORTAUDIO=OFF \
		-DALSOFT_BACKEND_PULSEAUDIO=OFF \
		-DALSOFT_BACKEND_SDL2=OFF \
		-DALSOFT_BACKEND_SDL3=OFF \
		-DALSOFT_BACKEND_SNDIO=OFF \
		-DALSOFT_BACKEND_OPENSL=ON \
		-DALSOFT_RTKIT=OFF \
		-DALSOFT_BACKEND_WAVE=ON
	require_file "$INSTALL_DIR/lib/libopenal.a"
	require_file "$INSTALL_DIR/lib/cmake/OpenAL/OpenALConfig.cmake"
}

main() {
	setup_toolchain
	local dep
	for dep in $BUILD_DEPS; do
		case "$dep" in
		ada)
			build_ada
			;;
		opus)
			build_opus
			;;
		rnnoise)
			build_rnnoise
			;;
		openal)
			build_openal
			;;
		openssl)
			build_openssl
			;;
		openh264)
			build_openh264
			;;
		libvpx)
			build_libvpx
			;;
		ffmpeg)
			build_ffmpeg
			;;
		zlib_minizip)
			build_zlib_minizip
			;;
		boost_regex)
			build_boost_regex
			;;
		tde2e)
			build_tde2e
			;;
		tg_owt)
			build_tg_owt
			;;
		all)
			build_ada
			build_opus
			build_rnnoise
			build_openal
			build_openssl
			build_openh264
			build_libvpx
			build_ffmpeg
			build_zlib_minizip
			build_boost_regex
			build_tde2e
			build_tg_owt
			;;
		*)
			die "unsupported development dependency: $dep"
			;;
		esac
	done
	log "development deps ready in $INSTALL_DIR"
}

main "$@"
