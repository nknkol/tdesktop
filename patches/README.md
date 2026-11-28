# HarmonyOS Dependency Patch Sets

Except for Telegram Desktop itself, keep dependency source changes here as
patches. Build scripts should replay these patch series before configuring the
dependency. Avoid undocumented manual edits inside dependency source checkouts.

Apply Qt patches from the repository root:

```bash
./scripts/harmony/apply-qt-patches-harmony.sh
```

`./harmony.sh qt` runs the same patch step before configuring Qt.

Current patch modules:

```text
patches/ada/series
patches/opus/series
patches/openal-soft/series
patches/openssl/series
patches/tde2e/series
patches/tg_owt/series
patches/qtbase/series
```

`qtsvg`, `qtimageformats`, `desktop-rnnoise`, `openh264`, `libvpx`,
`ffmpeg`, `zlib`, `minizip`, and `boost` currently build without local source
patches.

Qt source checkouts are initialized separately by:

```bash
./harmony.sh qt-init
```

Telegram submodule changes are kept under `patches/submodules/` and applied by:

```bash
./harmony.sh submodule-patches
```
