#!/usr/bin/env zsh
#
# build-qt-harmony.sh
# 在鸿蒙 PC 上自举编译 Qt 6 for OHOS
#
# Qt 构建系统只把 OHOS 当作交叉编译目标，不支持 OHOS 原生编译。
# 在鸿蒙设备上需要两步自举：
#   Step 1 — 用 uname-is-linux 伪装成 Linux，原生编译宿主 Qt
#            → 产出 moc/rcc/uic 等工具
#   Step 2 — 用宿主 Qt 的工具"交叉编译"OHOS 版 Qt
#            → 传 OHOS_ARCH + QT_HOST_PATH
#
# 用法:
#   ./scripts/harmony/build-qt-harmony.sh
#
# 前置条件:
#   brew install devel-base uname-is-linux
#
# 选项:
#   --qt-src PATH     Qt 源码路径（默认 ./third_party/qt/qtbase）
#   --clean           清理后重新编译
#   -j N              编译并行度（默认 nproc）
#   -v, --verbose     详细日志
#   -h, --help        显示帮助

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

# ── 默认值 ──────────────────────────────────────────────────

BUILD_ROOT="${BUILD_ROOT:-$ROOT_DIR/.build}"
HOST_TOOLS_ROOT="${HOST_TOOLS_ROOT:-$BUILD_ROOT/build-host-tools/install}"
RUNTIME_DEPS_DIR="${RUNTIME_DEPS_DIR:-$BUILD_ROOT/build-runtime-ohos/install}"
QT_SRC_ROOT="${QT_SRC_ROOT:-$ROOT_DIR/third_party/qt}"
QT_SRC="${QT_SRC:-$QT_SRC_ROOT/qtbase}"
OLD_QT_SRC="${OLD_QT_SRC:-$ROOT_DIR/qtbase}"
HOST_BUILD="${HOST_BUILD:-$BUILD_ROOT/build-qt-host}"
OHOS_BUILD="${OHOS_BUILD:-$BUILD_ROOT/build-qt-ohos}"
CLEAN=0
BUILD_JOBS="${BUILD_JOBS:-$(nproc 2>/dev/null || echo 4)}"
OHOS_ARCH="${OHOS_ARCH:-arm64-v8a}"
OHOS_SDK_ROOT="${OHOS_SDK_ROOT:-"$(brew --prefix ohos-sdk 2>/dev/null || true)"}"
source "$SCRIPT_DIR/host-tools-harmony.sh"
harmony_host_tools_init "$HOST_TOOLS_ROOT"

# 源于 Harmonybrew 文档：TMPDIR 必须指向非 HMDFS 目录
TMPDIR="${TMPDIR:-/data/storage/el2/base/files/tmp}"

# ── 辅助函数 ────────────────────────────────────────────────

log()    { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn()   { printf '\033[1;33mWARN:\033[0m %s\n' "$*" >&2; }
die()    { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }
require_cmd() { command -v "$1" >/dev/null 2>&1 || die "缺少命令: $1. brew install $1" }

source "$SCRIPT_DIR/build-options-harmony.sh"
setup_harmony_build_options Release

usage() { sed -n '/^# 用法:/,/^$/p' "$0" | sed 's/^# //'; exit "${1:-0}"; }

ensure_cmake_source_matches() {
    local build="$1"
    local source="$2"
    local cache="$build/CMakeCache.txt"
    local cached=""
    if [[ -f "$cache" ]]; then
        cached="$(sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "$cache" | tail -n 1)"
    fi
    if [[ -n "$cached" && "$cached" != "$source" ]]; then
        if [[ "$cached" == "$OLD_QT_SRC" ]]; then
            log "  迁移 Qt build 源码路径: $cached → $source"
            OLD_QT_SRC="$cached" repair_qt_metadata_source_paths "$build"
            cached="$(sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "$cache" | tail -n 1)"
        fi
    fi
    if [[ -n "$cached" && "$cached" != "$source" ]]; then
        die "$build was configured for $cached.
  Current source is $source.
  Re-run with --clean if you want to rebuild this Qt tree."
    fi
}

repair_qt_metadata_source_paths() {
    QT_SRC="$QT_SRC" OLD_QT_SRC="$OLD_QT_SRC" "$SCRIPT_DIR/repair-qt-source-paths-harmony.sh" "$1"
}

compute_patch_series_fingerprint() {
    local module="$1"
    local series="$ROOT_DIR/patches/$module/series"
    if [[ ! -f "$series" ]]; then
        printf 'none\n'
        return 0
    fi
    (
        printf 'module %s\n' "$module"
        printf 'build-options %s\n' "$HARMONY_BUILD_OPTIONS_SIGNATURE"
        while IFS= read -r entry || [[ -n "$entry" ]]; do
            entry="${entry%%#*}"
            entry="${entry#"${entry%%[![:space:]]*}"}"
            entry="${entry%"${entry##*[![:space:]]}"}"
            if [[ -z "$entry" ]]; then
                continue
            fi
            local patch="$ROOT_DIR/patches/$module/$entry"
            if [[ ! -f "$patch" ]]; then
                die "missing patch file: $patch"
            fi
            printf 'patch %s\n' "$entry"
            git -C "$ROOT_DIR" hash-object "$patch"
        done < "$series"
    ) | git hash-object --stdin
}

patch_fingerprint_file() {
    printf '%s/.qtbase-patches.hash\n' "$1"
}

patch_fingerprint_matches() {
    local build="$1"
    local fingerprint="$2"
    local fingerprint_file
    fingerprint_file="$(patch_fingerprint_file "$build")"
    [[ -f "$fingerprint_file" ]] && [[ "$(cat "$fingerprint_file")" == "$fingerprint" ]]
}

write_patch_fingerprint() {
    local build="$1"
    local fingerprint="$2"
    printf '%s\n' "$fingerprint" > "$(patch_fingerprint_file "$build")"
}

# ── 参数解析 ────────────────────────────────────────────────

while [ $# -gt 0 ]; do
    case "$1" in
        --qt-src)     QT_SRC="$2"; shift ;;
        --qt-src=*)   QT_SRC="${1#*=}" ;;
        --clean)      CLEAN=1 ;;
        -j)           BUILD_JOBS="$2"; shift ;;
        -j*)          BUILD_JOBS="${1#-j}" ;;
        -v|--verbose) VERBOSE=1 ;;
        -h|--help)    usage 0 ;;
        *)            die "未知参数: $1" ;;
    esac
    shift
done

# ── 环境检测 ────────────────────────────────────────────────

check_environment() {
    log "检查编译环境"

    require_cmd ninja
    require_cmd python3

    # 确保 TMPDIR 存在且非 HMDFS
    mkdir -p "$TMPDIR"
    export TMPDIR

    # 鸿蒙 PC 禁止 LD_PRELOAD 劫持 /usr/bin/ 下的系统命令。
    # 必须用 brew 安装的 cmake（在 ~/.harmonybrew 下）才能被 uname-is-linux 劫持。
    if ! command -v cmake >/dev/null 2>&1; then
        die "需要 cmake: brew install cmake"
    fi
    CMAKE_BIN="$(which cmake)"
    if [[ "$CMAKE_BIN" == /usr/bin/* ]]; then
        die "系统 cmake ($CMAKE_BIN) 无法被 LD_PRELOAD 劫持。
  请安装 brew 版 cmake 并确保它在 PATH 中优先于 /usr/bin:
    brew install cmake
    hash -r
    which cmake  # 应显示 ~/.harmonybrew/... 路径"
    fi
    log "  cmake:        $CMAKE_BIN"

    # 检查 uname-is-linux（Step 1 伪装 Linux 用）
    UNAME_SO="${UNAME_SO:-}"
    if [[ -z "${UNAME_SO:-}" && -f "$HOST_TOOLS_ROOT/opt/uname-is-linux/lib/libuname.so" ]]; then
        UNAME_SO="$HOST_TOOLS_ROOT/opt/uname-is-linux/lib/libuname.so"
    fi
    if [[ -z "${UNAME_SO:-}" ]] && command -v brew >/dev/null 2>&1; then
        UNAME_SO="$(brew --prefix 2>/dev/null || true)/opt/uname-is-linux/lib/libuname.so"
    fi
    if [[ ! -f "$UNAME_SO" ]]; then
        die "需要 uname-is-linux: brew install uname-is-linux 或提供 UNAME_SO/HOST_TOOLS_ROOT"
    fi

    # OHOS SDK（提供 clang/clang++ 及 sysroot libc++）
    if [[ -z "${OHOS_SDK_ROOT:-}" ]]; then
        if command -v brew >/dev/null 2>&1; then
            OHOS_SDK_ROOT="$(brew --prefix ohos-sdk 2>/dev/null || true)"
        fi
    fi
    if [[ -z "$OHOS_SDK_ROOT" || ! -d "$OHOS_SDK_ROOT/native" ]]; then
        die "需要 ohos-sdk: brew install ohos-sdk 或设置 OHOS_SDK_ROOT"
    fi
    export OHOS_SDK_ROOT

    if [[ -z "${NODE_ADDON_API_ROOT:-}" ]]; then
        local node_addon_api="$BUILD_ROOT/build-node-addon-api/node_modules/node-addon-api"
        if [[ -f "$node_addon_api/napi.h" ]]; then
            NODE_ADDON_API_ROOT="$node_addon_api"
        fi
    fi
    if [[ -z "${NODE_ADDON_API_ROOT:-}" || ! -f "$NODE_ADDON_API_ROOT/napi.h" ]]; then
        die "需要 node-addon-api: ./harmony.sh node-addon-api"
    fi
    export NODE_ADDON_API_ROOT

    if [[ ! -f "$RUNTIME_DEPS_DIR/include/fontconfig/fontconfig.h" || ! -f "$RUNTIME_DEPS_DIR/lib/libfontconfig.so" ]]; then
        die "需要 source-built runtime deps: ./scripts/harmony/build-runtime-deps-harmony.sh"
    fi
    FONTCONFIG_INCLUDE_DIR="$RUNTIME_DEPS_DIR/include"
    FONTCONFIG_LIBRARY="$RUNTIME_DEPS_DIR/lib/libfontconfig.so"
    export FONTCONFIG_INCLUDE_DIR FONTCONFIG_LIBRARY

    # 目标三元组
    case "$OHOS_ARCH" in
        arm64-v8a)   OHOS_TARGET="aarch64-linux-ohos" ;;
        x86_64)      OHOS_TARGET="x86_64-linux-ohos" ;;
        *)           die "未知 OHOS_ARCH: $OHOS_ARCH" ;;
    esac

    log "  TMPDIR:       $TMPDIR"
    log "  uname 伪装:   $UNAME_SO"
    log "  OHOS SDK:     $OHOS_SDK_ROOT"
    log "  node-addon:   $NODE_ADDON_API_ROOT"
    log "  host tools:   $HOST_TOOLS_ROOT"
    log "  runtime deps: $RUNTIME_DEPS_DIR"
    log "  Target:       $OHOS_TARGET"
    log "  Qt 源码:      $QT_SRC"
    log "  Jobs:         $BUILD_JOBS"
    log "  编译选项:     $HARMONY_BUILD_OPTIONS_SIGNATURE"
    log "环境检查完成"
}

# ── Step 1: 伪装 Linux 原生编译宿主 Qt ──────────────────────

build_host_qt() {
    log "Step 1/2：原生编译宿主 Qt（uname-is-linux 伪装 + 原生 Clang）"

    local stamp="$HOST_BUILD/.done"
    local harmonydeployqt="$HOST_BUILD/bin/harmonydeployqt"
    if [[ -f "$stamp" && -x "$harmonydeployqt" ]] && [[ "$CLEAN" -eq 0 ]]; then
        if patch_fingerprint_matches "$HOST_BUILD" "$QTBASE_PATCH_FINGERPRINT"; then
            repair_qt_metadata_source_paths "$HOST_BUILD"
            log "  已编译，跳过"
            return 0
        fi
        log "  Qt patch 已变化，增量重编宿主 Qt"
        rm -f "$stamp"
    fi

    [[ "$CLEAN" -eq 1 ]] && rm -rf "$HOST_BUILD"
    ensure_cmake_source_matches "$HOST_BUILD" "$QT_SRC"

    # 找 OHOS SDK 的 clang/clang++（避免 llvm-gcc-compat 的 CC 包装器）
    local OHOS_LLVM="$OHOS_SDK_ROOT/native/llvm/bin"
    local OHOS_SYSROOT_LIB="$OHOS_SDK_ROOT/native/sysroot/usr/lib/$OHOS_TARGET"

    # OHOS 私有头文件软链：必须在 cmake 配置后创建（cmake 配置可能清理 include）。
    # 移到 cmake -B 之后、cmake --build 之前执行。
    # uname-is-linux 劫持 uname() + QT_QMAKE_TARGET_MKSPEC 双保险绕过平台检测。
    export LD_PRELOAD="$UNAME_SO"

    env -u OHOS_SDK_ROOT -u OHOS_ARCH -u OHOS_NATIVE_ABI_LEVEL \
    cmake -B "$HOST_BUILD" -S "$QT_SRC" \
        -DQT_QMAKE_TARGET_MKSPEC=linux-clang \
        -DCMAKE_C_COMPILER="$OHOS_LLVM/clang" \
        -DCMAKE_CXX_COMPILER="$OHOS_LLVM/clang++" \
        -DCMAKE_LIBRARY_PATH="$OHOS_SYSROOT_LIB" \
        -DCMAKE_C_FLAGS="-march=armv8-a+crypto -U__OHOS__ -D__MUSL__=1" \
        -DCMAKE_CXX_FLAGS="-march=armv8-a+crypto -U__OHOS__ -D__MUSL__=1 -D_LIBCPP_HAS_MUSL_LIBC -DQT_OHOS_HOST_BUILD" \
        -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
        "${CMAKE_OPTIMIZATION_ARGS[@]}" \
        -DFEATURE_ohos=OFF \
        -DQT_BUILD_EXAMPLES=OFF \
        -DQT_BUILD_TESTS=OFF \
        -DBUILD_qt3d=OFF \
        -DBUILD_qtshadertools=OFF \
        -DBUILD_qtdeclarative=OFF \
        -DBUILD_qtquick3d=OFF \
        -DBUILD_qtwebengine=OFF \
        -DBUILD_qttools=OFF \
        -DBUILD_qtwayland=OFF \
        -DBUILD_qtsvg=OFF \
        -DBUILD_qtimageformats=OFF \
        -DINPUT_opengl=no \
        -DBUILD_WITH_PCH=OFF \
        -GNinja

    cmake --build "$HOST_BUILD" --target Core --parallel "$BUILD_JOBS"
    cmake --build "$HOST_BUILD" --target moc  --parallel "$BUILD_JOBS" 2>/dev/null || true
    cmake --build "$HOST_BUILD" --target rcc  --parallel "$BUILD_JOBS" 2>/dev/null || true
    cmake --build "$HOST_BUILD" --target uic  --parallel "$BUILD_JOBS" 2>/dev/null || true
    cmake --build "$HOST_BUILD" --target harmonydeployqt --parallel "$BUILD_JOBS"

    unset LD_PRELOAD
    touch "$stamp"
    write_patch_fingerprint "$HOST_BUILD" "$QTBASE_PATCH_FINGERPRINT"
    repair_qt_metadata_source_paths "$HOST_BUILD"
    log "  宿主 Qt 编译完成 → $HOST_BUILD"
}

# ── Step 2: 用宿主 Qt 编译 OHOS 版 Qt ────────────────────────

build_ohos_qt() {
    log "Step 2/2：编译 OHOS 版 Qt（约 30-60 分钟）"

    local stamp="$OHOS_BUILD/.done"
    if [[ -f "$stamp" ]] && [[ "$CLEAN" -eq 0 ]]; then
        if patch_fingerprint_matches "$OHOS_BUILD" "$QTBASE_PATCH_FINGERPRINT"; then
            repair_qt_metadata_source_paths "$OHOS_BUILD"
            log "  已编译，跳过"
            return 0
        fi
        log "  Qt patch 已变化，增量重编 OHOS Qt"
        rm -f "$stamp"
    fi

    [[ "$CLEAN" -eq 1 ]] && rm -rf "$OHOS_BUILD"
    ensure_cmake_source_matches "$OHOS_BUILD" "$QT_SRC"

    cmake -B "$OHOS_BUILD" -S "$QT_SRC" \
        -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
        "${CMAKE_OPTIMIZATION_ARGS[@]}" \
        -DOHOS_SDK_ROOT="$OHOS_SDK_ROOT" \
        -DOHOS_ARCH="$OHOS_ARCH" \
        -DOHOS_STL=c++_shared \
        -DNODE_ADDON_API_ROOT="$NODE_ADDON_API_ROOT" \
        -DNodeAddonApi_INCLUDE_DIR="$NODE_ADDON_API_ROOT" \
        -DFEATURE_fontconfig=ON \
        -DFontconfig_INCLUDE_DIR="$FONTCONFIG_INCLUDE_DIR" \
        -DFontconfig_LIBRARY="$FONTCONFIG_LIBRARY" \
        -DQT_HOST_PATH="$HOST_BUILD" \
        -DQT_BUILD_EXAMPLES=OFF \
        -DQT_BUILD_TESTS=OFF \
        -DQT_BUILD_BENCHMARKS=OFF \
        -DFEATURE_vulkan=OFF \
        -DBUILD_qt3d=OFF \
        -DBUILD_qtcharts=OFF \
        -DBUILD_qtconnectivity=OFF \
        -DBUILD_qtdeclarative=OFF \
        -DBUILD_qtgraphs=OFF \
        -DBUILD_qtlocation=OFF \
        -DBUILD_qtlottie=OFF \
        -DBUILD_qtmultimedia=OFF \
        -DBUILD_qtquick3d=OFF \
        -DBUILD_qtquicktimeline=OFF \
        -DBUILD_qtremoteobjects=OFF \
        -DBUILD_qtscxml=OFF \
        -DBUILD_qtsensors=OFF \
        -DBUILD_qtserialbus=OFF \
        -DBUILD_qtserialport=OFF \
        -DBUILD_qtshadertools=OFF \
        -DBUILD_qtvirtualkeyboard=OFF \
        -DBUILD_qtwebchannel=OFF \
        -DBUILD_qtwebengine=OFF \
        -DBUILD_qtwebsockets=OFF \
        -DBUILD_qtwebview=OFF \
        -DBUILD_qt5compat=OFF \
        -DFEATURE_dbus=OFF \
        -DFEATURE_printsupport=OFF \
        -GNinja

    cmake --build "$OHOS_BUILD" --parallel "$BUILD_JOBS"

    touch "$stamp"
    write_patch_fingerprint "$OHOS_BUILD" "$QTBASE_PATCH_FINGERPRINT"
    repair_qt_metadata_source_paths "$OHOS_BUILD"
    log "  OHOS Qt 编译完成 → $OHOS_BUILD"
}

# ── 主流程 ───────────────────────────────────────────────────

main() {
    echo ""
    echo "══════════════════════════════════════════════════════════"
    echo "  Qt 6 for HarmonyOS — 自举编译"
    echo ""
    echo "  Step 1: uname-is-linux 伪装 Linux → 原生编宿主 Qt"
    echo "  Step 2: 宿主 Qt 工具交叉编译 OHOS 版 Qt"
    echo "══════════════════════════════════════════════════════════"
    echo ""

    QTBASE_SRC="$QT_SRC" "$SCRIPT_DIR/apply-qt-patches-harmony.sh"
    QTBASE_PATCH_FINGERPRINT="$(compute_patch_series_fingerprint qtbase)"
    export QTBASE_PATCH_FINGERPRINT
    check_environment
    build_host_qt
    build_ohos_qt

    echo ""
    echo "══════════════════════════════════════════════════════════"
    echo "  完成！"
    echo "  宿主 Qt:  $HOST_BUILD"
    echo "  OHOS Qt:  $OHOS_BUILD"
    echo "══════════════════════════════════════════════════════════"
}

main
