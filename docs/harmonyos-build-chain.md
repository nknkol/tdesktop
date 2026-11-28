# Telegram Desktop HarmonyOS Build Chain

This document records the currently working HarmonyOS PC build chain. Keep it as the baseline when later cleaning or rebasing the port.

## Baseline

- Host: HarmonyOS PC.
- Target ABI: `arm64-v8a`.
- Unified build root: `.build`.
- Host tools source prefix: `.build/build-host-tools/install`.
- Target runtime dependency prefix: `.build/build-runtime-ohos/install`.
- Qt target prefix: `.build/build-qt-ohos`.
- Qt host tools prefix: `.build/build-qt-host`.
- Telegram build tree: `.build/build-tdesktop-ohos`.
- OHOS third-party dependency prefix: `.build/build-deps-ohos/install`.
- Fixed HAP project used for DevEco/Hvigor: `harmonyos`.
- Optional generated HAP project scratch path: `.build/harmonyos-generated`.
- HarmonyOS build scripts: `scripts/harmony`.
- Root build dispatcher: `./harmony.sh`.
- Qt source checkouts: `third_party/qt`.
- node-addon-api header prefix: `.build/build-node-addon-api`.

`third_party/qt/` is intentionally ignored by git. It holds local external Qt
checkouts; Qt source changes must be represented by patches under `patches/`
and replayed by the scripts.
Pinned Qt source versions live in `scripts/harmony/qt-sources.env`.
The pinned `node-addon-api` package version lives in
`scripts/harmony/node-addon-api.env`.

The pinned qtbase revision tracks `origin/dev` of `qt/qtbase` (HarmonyOS work
lands there). Two upstream changes need to be kept in mind when bumping it:

- Qt renamed `Q_OS_OHOS` to `Q_OS_HARMONY`; the OHOS builds of this repository
  rely on `Q_OS_HARMONY` internally but keep using `Q_OS_OHOS`, which the root
  `CMakeLists.txt` defines for every OHOS target.
- Qt replaced `qt_set_harmonyos_app_metadata()` / `qt_set_harmonyos_module_metadata()`
  with target properties (`QT_HARMONYOS_APP_LABEL`, `QT_HARMONYOS_COMPATIBLE_SDK_VERSION`,
  `QT_HARMONYOS_MODULE_DEVICE_TYPES`, `QT_HARMONYOS_ABILITY_ORIENTATION`, ...).
- Qt auto-detects an OHOS cross build from `OHOS_SDK_ROOT` / `OHOS_ARCH`, so the
  native host-tools build unsets those variables before configuring.
Telegram submodule changes are stored as patch series under
`patches/submodules/` and replayed against upstream submodule checkouts.

## Dependency Boundaries

Keep build-time tools and target runtime libraries separated.

Every script calls `harmony_host_tools_init` from
`scripts/harmony/host-tools-harmony.sh`, which keeps the two host tool roles
separate:

- `ninja` comes from the SDK build tools,
  `<sdk>/native/build-tools/cmake/bin/ninja`, and every CMake configure passes
  it as `-DCMAKE_MAKE_PROGRAM`. A build therefore does not depend on a
  separately installed ninja or on a `depot_tools` wrapper earlier in `PATH`.
- `cmake` stays the host cmake from `PATH` (`.harmonybrew`). This project
  requires CMake 3.31 and the SDK ships 3.28, so the SDK build-tools directory
  is deliberately not prepended to `PATH`; it would shadow the host cmake.

If present, this prefix is still prepended to `PATH`:

```text
.build/build-host-tools/install/bin
```

Remaining host tools come from `.harmonybrew` packages:

```text
cmake
meson
gperf
patchelf
binary-sign-tool-fix
uname-is-linux
ohos-sdk
```

Host Qt tools (`moc`, `rcc`, `uic`) built under `.build/build-qt-host` are the
exception: they link `.harmonybrew` `pcre2` with an absolute
`Cellar/<version>/lib` RUNPATH, so a `pcre2` upgrade breaks them until the host
tools are rebuilt. See "Failure Modes Already Fixed".

These tools run on the build machine and must not be treated as target
runtime inputs, except for SDK runtime files such as `libc++_shared.so`.

Target development dependencies live under:

```text
.build/build-deps-ohos/install
```

This prefix provides static development libraries such as OpenSSL, FFmpeg,
OpenAL, Opus, libvpx, OpenH264, Boost, ada, rnnoise, minizip, tdutils, tde2e,
and tg_owt.

The source bootstrap entry point is:

```bash
./harmony.sh deps
```

Qt's OHOS build also needs `node-addon-api` headers for N-API integration.
Install the pinned header package under `.build` with:

```bash
./harmony.sh node-addon-api
```

Apply Telegram submodule patch sets before configuring Telegram:

```bash
./harmony.sh submodule-patches
```

The source-built development dependency set currently includes:

```text
ada
opus
desktop-rnnoise
openal-soft
openssl
openh264
libvpx
ffmpeg
zlib
minizip
boost_regex
tde2e
tdutils
tg_owt
```

These are built from pinned upstream commits with OHOS SDK clang/libc++. Ada
uses the local dependency patch set. Clean `ada` v3.4.4 fails with the OHOS SDK
because `std::ranges::replace` is missing from the SDK libc++;
`patches/ada/0001-ohos-avoid-std-ranges-algorithms.patch` keeps the source
build on the SDK toolchain.

Opus uses a small CMake patch for the `arm64-v8a` build. The script explicitly
sets `OPUS_PRESUME_NEON=ON`; without the patch, upstream CMake still prints a
misleading runtime CPU detection error message even though NEON is mandatory for
this target ABI.

OpenAL is configured as a static library with RTKit and desktop audio backends
disabled. This avoids pulling `.harmonybrew` DBus into target dependency
metadata; only the WaveFile and Null backends are enabled in this bootstrap
phase.

OpenSSL is configured through its native `Configure` build system with
`linux-aarch64 no-shared no-tests no-apps no-docs`. `CC`, `AR`, and `RANLIB`
come from the OHOS SDK. The install step provides `libcrypto.a`, `libssl.a`,
pkg-config metadata, and OpenSSL's CMake package config. OpenSSL also installs
`lib/ossl-modules/legacy.so`; this is a source-built OHOS module, but it is not
part of Telegram's HAP staging list unless explicitly added later.

OpenH264 is built with its upstream Makefile in an out-of-source build
directory, using `OS=linux ARCH=arm64` and OHOS SDK clang/llvm-ar. Only
`install-static` is used, so the install prefix receives `libopenh264.a`,
headers, and `openh264.pc`.

libvpx is configured with `--target=arm64-linux-gcc`, VP8/VP9/WebM enabled,
tools/tests/docs disabled, and static library output only. Its temporary
configure directory is fixed under `.build/build-deps-ohos/tmp` instead of a
system temp path.

FFmpeg is built from commit `e38092ef9395d7049f871ef4d5411eb410e283e0` with
the OHOS SDK toolchain, static libraries only, programs/docs/network/autodetect
disabled, and the limited Telegram codec/container/filter set enabled. It
consumes the source-built OpenH264, Opus, and libvpx outputs from
`.build/build-deps-ohos/install`.

The development zlib static library is rebuilt from the same runtime zlib
source tree under `.build/build-runtime-ohos/src/zlib-1.3.1`, keeping the
development `libz.a` aligned with the packaged runtime `libz.so.1.3.1`. zlib
1.3.1 does not install a CMake package, so `build-deps-harmony.sh` writes a
small static-only `ZLIBConfig.cmake` for dependents such as minizip.

minizip is built from the zlib 1.3.1 `contrib/minizip` sources through a small
generated CMake project under `.build/build-deps-ohos/build/minizip-project`.
No minizip source patch is needed.

Boost 1.90.0 is built from the source archive as a narrow `boost_regex` target.
The script builds or reuses Boost's source-built `b2` host tool, extends b2 with
`target-os=ohos`, disables ICU, stages only `libboost_regex.a`, and then copies
the `boost/` headers into the development prefix. Telegram's OHOS Boost CMake
branch consumes only `.build/build-deps-ohos/install/include` and
`.build/build-deps-ohos/install/lib/libboost_regex.a`.

tde2e is built from TDLib commit `51743dfd01dff6179e2d8f7095729caa4e2222e9`
with `TD_E2E_ONLY=ON`. The script first runs a host-side CMake build to generate
TL sources such as `td/generate/auto/td/telegram/e2e_api.cpp`, then configures
the OHOS target build with the SDK toolchain. `TDUTILS_MIME_TYPE=OFF` matches
the previous working build and avoids requiring generated MIME conversion
sources. The installed target libraries are `libtde2e.a` and `libtdutils.a`.

tg_owt is built from commit `5c5c71258777d0196dbb3a09cc37d2f56ead28ab` with
recursive submodules initialized at the commits recorded by upstream. It uses
`TG_OWT_SPECIAL_TARGET=ohos`, disables X11, PipeWire, and audio backend
helpers, and consumes the source-built OpenSSL, FFmpeg, Opus, OpenH264, and
libvpx headers from `.build/build-deps-ohos/install`. The libyuv JPEG headers
come from the Qt source tree at
`third_party/qt/qtbase/src/3rdparty/libjpeg/src`; the final Telegram link still
resolves JPEG through `desktop-app::external_jpeg`.
`patches/tg_owt/0001-ohos-platform-compatibility.patch` provides the current
OHOS-specific source compatibility changes.

Compiler policy for this layer is: use the OHOS SDK toolchain first. Use
`llvm@21` only for a dependency after an SDK-specific compiler/libc++ failure is
confirmed and recorded.

`scripts/harmony/build-deps-harmony.sh` now rebuilds the complete current development
dependency prefix from pinned source inputs.

Target runtime libraries that are packaged into the HAP come from:

```text
.build/build-runtime-ohos/install
```

Build them with:

```bash
./harmony.sh runtime-deps
```

This source-built prefix provides:

```text
fontconfig
freetype
expat
bzip2
libpng
zlib
```

The runtime bootstrap post-processes only the shared libraries that need
same-directory transitive lookup while they are used from the build prefix:

```text
libfontconfig.so.1
libfreetype.so.6
libpng16.so.16
```

For these files the script removes any old `.codesign` section, sets
`RUNPATH=$ORIGIN`, and then signs the modified ELF. Do not copy these runtime
libraries into `.build/build-qt-ohos/lib`; Qt and Telegram should reference the
runtime prefix or the HAP staging directory instead.

`gettext/libintl` is optional. The runtime bootstrap configures fontconfig with
NLS disabled, so `libintl.so.8` should not be required in the default source
build. If `libintl.so.8` exists in the runtime prefix, the staging script will
package it.

Fontconfig is intentionally built with Meson instead of autotools. On HarmonyOS
PC, autotools `config.status` can fail while creating and then writing temporary
files; Meson avoids that failure mode in the current build.

Packaged runtime `.so` files must not come from `.harmonybrew/lib` by default.
The only SDK-provided runtime library currently staged directly from the OHOS
SDK is `libc++_shared.so`.

## Qt Bootstrap Scope

Except for Telegram Desktop source changes in this repository, source changes to
Qt or any other dependency must be stored as patches and replayed by build
scripts. Do not rely on manual edits inside dependency source checkouts.

The Qt bootstrap starts by applying the local Qt patch set:

```bash
./scripts/harmony/apply-qt-patches-harmony.sh
```

Patch series live under:

```text
patches/qtbase/series
patches/qtsvg/series
patches/qtimageformats/series
```

Only `qtbase` currently has local source patches. `qtsvg` and
`qtimageformats` are built without source changes.

Initialize or refresh the external Qt checkouts with:

```bash
./harmony.sh qt-init
```

The Qt build itself is split into two fixed steps:

```bash
./harmony.sh qt
./harmony.sh qt-addons
```

`scripts/harmony/build-qt-harmony.sh` builds:

```text
.build/build-qt-host
.build/build-qt-ohos
```

The host Qt tools are built first with `uname-is-linux` because Qt needs host
executables such as `moc`, `rcc`, `uic`, and `harmonydeployqt` while
cross-compiling target Qt. The OHOS Qt target build then uses those host tools
through `QT_HOST_PATH`.
`scripts/harmony/build-qt-harmony.sh` runs
`scripts/harmony/apply-qt-patches-harmony.sh` before configuring Qt, so a clean
`third_party/qt/qtbase` checkout is patched automatically.

`scripts/harmony/build-qt-addons-harmony.sh` installs the Telegram-required
add-on modules into `.build/build-qt-ohos`:

```text
QtSvg
plugins/iconengines/libqsvgicon.so
plugins/imageformats/libqsvg.so
plugins/imageformats/libqwebp.so
```

The Qt build actions and patch replay are scripted, but Qt source checkout is
not yet bootstrapped. For long-term maintenance, pin Qt source commits before
relying on a clean machine rebuild. The expected local checkout layout is:

```text
third_party/qt/qtbase
third_party/qt/qtsvg
third_party/qt/qtimageformats
third_party/qt/qtshadertools
```

Root directories such as `build-qt-host`, `build-qt-host-test`,
`build-qt-ohos`, `build-qt-ohos-test`, `build-qtsvg-ohos-test`,
`build-qtimageformats-ohos`, and `build-qtshadertools-host-test` are legacy
Qt build roots. The fixed scripts no longer create them by default.

If an old CMake cache was configured against the previous root-level Qt source
paths, rerun the relevant Qt command with a clean rebuild:

```bash
./harmony.sh qt --clean
CLEAN=1 ./harmony.sh qt-addons
```

## Build Steps

Debug builds use `-g1` (`CMAKE_C_FLAGS_DEBUG` / `CMAKE_CXX_FLAGS_DEBUG` in
`build-tdesktop-harmony.sh`) instead of full DWARF. Full debug info made
`libTelegram.so` 7.1 GB; linking it needs enough anonymous memory that the
system UI can stall on this 32 GB machine. `-g1` keeps function names and line
tables for symbolized stacks while cutting the link artifact to roughly a
sixth, which also makes every relink much cheaper. Build a separate tree with
full `-g` only when local variable inspection is actually needed.

1. Build target runtime libraries:

```bash
./harmony.sh runtime-deps
```

2. Build migrated target development libraries:

```bash
./harmony.sh deps
```

This currently builds `ada`, `opus`, `desktop-rnnoise`, `openal-soft`,
`openssl`, `openh264`, `libvpx`, `ffmpeg`, `zlib`, `minizip`, `boost_regex`,
`tde2e`, `tdutils`, and `tg_owt`.

3. Build Qt base and OHOS QPA:

```bash
./harmony.sh qt
```

4. Build Qt add-on modules required by Telegram:

```bash
./harmony.sh qt-addons
```

This installs `QtSvg`, `qsvgicon`, `qsvg`, and `qwebp` into `.build/build-qt-ohos`. `qwebp` is required because Telegram emoji sprites are WebP resources.

5. Configure and build Telegram:

```bash
./harmony.sh tdesktop
```

The default target is `Telegram`, producing:

```text
.build/build-tdesktop-ohos/Telegram/libTelegram.so
```

The Telegram configure/build script does not inject runtime libraries through
`LD_LIBRARY_PATH`. Its build inputs are the source-built development prefix and
the Qt prefix; runtime libraries are staged separately.

Use `.build/build-tdesktop-ohos` as the canonical Telegram build tree. Root
directories with names such as `build-tdesktop-ohos`,
`build-tdesktop-ohos-llvm21`, `build-tdesktop-ohos-llvm21-env`,
`build-tdesktop-ohos-llvm21-fixed`, `build-tdesktop-ohos-llvm21-real`, and
`build-tdesktop-ohos-llvm21-toolchain` are previous compiler/toolchain
experiments or legacy build roots. They are not part of the fixed build chain
unless explicitly selected with `BUILD_DIR=...`.

Do not move old CMake build trees into `.build` with `mv` and expect them to
remain valid. CMake caches, Ninja files, Qt wrapper scripts, and installed Qt
prefix files can contain absolute build/install paths. Treat the old root
`build-*` directories as legacy artifacts: keep them only for comparison, or
delete them and rebuild through the fixed scripts.

6. Build or refresh Telegram native code directly, if needed:

```bash
cmake --build .build/build-tdesktop-ohos --target Telegram -j20
```

The fixed HarmonyOS project lives at:

```text
harmonyos
```

Edit ArkTS, XComponent wiring, DevEco signing settings, and other HAP project
files there directly. This directory is the source of truth for app-side
HarmonyOS adaptations.

Qt's default `Telegram_make_hap` output directory would be buried under the
target binary directory. The local Qt patch adds
`QT_HARMONYOS_DEPLOYMENT_OUTPUT_DIR`, and Telegram configures it to the scratch
path:

```text
.build/harmonyos-generated
```

That target is only for comparing or refreshing Qt's generated project output.
Do not use it as the day-to-day DevEco project, and do not point it at
`harmonyos`: `harmonydeployqt` rewrites project files and native libraries,
which can destroy signing settings in `build-profile.json5`.

Refresh the scratch project through the dispatcher:

```bash
./harmony.sh hap-project
```

7. Stage native libraries into the fixed HarmonyOS project:

```bash
./harmony.sh stage
```

By default this rewrites only:

```text
harmonyos/entry/libs/arm64-v8a
```

It copies only the curated native library set, strips and removes
RPATH/RUNPATH, then signs each staged `.so` / `.so.*` file. It does not touch
`build-profile.json5`, `entry/build-profile.json5`, ArkTS files, or signing
configuration.

8. Build the HAP from the fixed project with DevEco/Hvigor:

```bash
cd harmonyos
hvigorw assembleHap
```

On this machine `hvigorw` is not currently available in `PATH`, so the final
HAP file was not generated from the command line during this verification.

## Native Library Layout Rules

These rules are required for a working app:

- `libqohos.so` must be packaged only at:

```text
entry/libs/arm64-v8a/libqohos.so
```

- `libqohos.so` must not exist at:

```text
entry/libs/arm64-v8a/platforms/libqohos.so
```

Putting it under `platforms/` causes Qt to load a second copy of the same library. ArkTS initializes the root copy, while Qt QPA would use the `platforms/` copy; their static global state diverges and Qt hangs in `QOhosScreenManager()`.

- Qt plugins must use category directories without a leading `plugins/` directory:

```text
entry/libs/arm64-v8a/imageformats/libqwebp.so
entry/libs/arm64-v8a/imageformats/libqjpeg.so
entry/libs/arm64-v8a/iconengines/libqsvgicon.so
entry/libs/arm64-v8a/styles/libqohosstyle.so
entry/libs/arm64-v8a/tls/libqcertonlybackend.so
```

- Do not package `entry/libs/arm64-v8a/plugins/...`.
- Do not copy ordinary Qt plugins to the root libs directory.
- Strip and remove RPATH/RUNPATH before signing.
- Run `binary-sign-tool-fix sign` after every operation that changes ELF bytes.

`build-telegram-harmony.sh` enforces these layout rules and writes:

```text
entry/libs/arm64-v8a/native-libs.txt
```

## Verification

After staging, the following command should show no `platforms/libqohos.so`, no `plugins/`, and no root `libqwebp.so`:

```bash
find harmonyos/entry/libs/arm64-v8a \
  -maxdepth 3 -type f -printf '%P\n' | sort
```

Required key files:

```text
libTelegram.so
libqohos.so
imageformats/libqwebp.so
imageformats/libqjpeg.so
iconengines/libqsvgicon.so
styles/libqohosstyle.so
tls/libqcertonlybackend.so
```

Signature checks:

```bash
binary-sign-tool-fix display-sign \
  -inFile harmonyos/entry/libs/arm64-v8a/libqohos.so
binary-sign-tool-fix display-sign \
  -inFile harmonyos/entry/libs/arm64-v8a/imageformats/libqwebp.so
```

Both should report `code signature is self-sign`.

RPATH/RUNPATH checks:

```bash
/storage/Users/currentUser/.harmonybrew/opt/ohos-sdk/native/llvm/bin/llvm-readelf \
  -d harmonyos/entry/libs/arm64-v8a/libqohos.so \
  | grep -E 'RPATH|RUNPATH'
```

This should print nothing.

## Failure Modes Already Fixed

- Emoji crash in `Ui::Emoji::UniversalImages::generate()`:
  missing `imageformats/libqwebp.so`.

- White screen plus `BUSSINESS_THREAD_BLOCK_6S`:
  duplicate `libqohos.so` loaded from both root and `platforms/`.

- Missing `ninja` after a `.harmonybrew` cleanup:
  `CMakeCache.txt` pins `CMAKE_MAKE_PROGRAM` to
  `/storage/Users/currentUser/.harmonybrew/bin/ninja`, and `PATH` may then only
  resolve the `depot_tools` wrapper, which fails with `Could not find Ninja`.
  `brew install ninja` restores the recorded path; no reconfigure is needed.

- `moc` failing with `Error loading shared library libpcre2-16.so.0`:
  the host Qt tools carry a stale `pcre2` RUNPATH such as
  `.../Cellar/pcre2/10.47_1/lib` while `.harmonybrew` has moved on. The failure
  surfaces as an AutoMoc subprocess error, not as a compiler error. Run
  `./scripts/harmony/repair-host-tool-rpaths-harmony.sh`; it rewrites stale
  `Cellar/<name>/<version>` entries to `brew --prefix <name>` (the `opt` link,
  which survives upgrades). `LD_LIBRARY_PATH="$(brew --prefix pcre2)/lib"` is
  the temporary workaround.

- Codegen tools reported as `stored deps info out of date`:
  `codegen_emoji`, `codegen_style`, and `codegen_lang` end up with an mtime a
  few tens of milliseconds later than the one ninja recorded, so every build
  regenerates their outputs and re-runs every dependent. Align them with the
  recorded mtime (copy out, `touch -d` with the timestamp from
  `ninja -d explain`, copy back); they cannot be touched in place because they
  are sealed executables.

- Ninja older than 1.13 removing `.ninja_log` when run with `-n`:
  a dry run leaves the tree without command hashes, so the next real build
  re-runs every edge. `scripts/harmony/host-tools-harmony.sh` therefore only
  accepts a ninja reported as 1.13 or newer, and prefers the CLI tools SDK copy
  over the one bundled in the `.harmonybrew` `ohos-sdk` package.

- Every edge rebuilding on an incremental build:
  the build tree has no `.ninja_log`, so ninja has no per-output command hashes
  and re-runs everything (`ninja -d explain` reports `command line not found in
  log`). One successful build recreates the log. A killed ninja process can
  leave the tree in this state.

- `patchelf` on a host Qt tool failing with `open: Operation not permitted`:
  built host tools are sealed executables, so they cannot be modified in
  place; even plain `touch` fails while `rm` and replace still work. Replace
  the file and re-sign it (`llvm-strip`, then
  `binary-sign-tool-fix sign -selfSign 1`), or the tool stops running with
  `Operation not permitted`. The repair script does this and keeps the original
  under `.build/build-qt-host/.rpath-backup`.

- Broken signatures after ELF post-processing:
  strip, objcopy, and patchelf must happen before signing.

## Current Scope

This chain fixes the Qt patch replay, Qt build actions, runtime library
bootstrap, first development dependency bootstrap (`ada`, `opus`,
`desktop-rnnoise`, `openal-soft`, `openssl`, `openh264`, `libvpx`, `zlib`,
`ffmpeg`, `minizip`, `boost_regex`, `tde2e`, `tdutils`, `tg_owt`), Telegram
build, and native library staging/deploy packaging path.
