# Third-Party Source Checkouts

This directory is for external source trees that are required by the HarmonyOS
build but are not part of the Telegram Desktop repository.

Current convention:

```text
third_party/qt/qtbase
third_party/qt/qtsvg
third_party/qt/qtimageformats
third_party/qt/qtshadertools
```

`third_party/qt/` is ignored by git. Keep source changes to Qt and other
dependencies as patches under `patches/`, then replay them from the build
scripts.

Initialize or refresh pinned Qt checkouts with:

```bash
./harmony.sh qt-init
```

Pinned Qt commits are recorded in `scripts/harmony/qt-sources.env`.
