# HarmonyOS Build Scripts

Run these through the repository-root dispatcher unless you are debugging one
phase directly:

```bash
./harmony.sh qt-init
./harmony.sh submodule-patches
./harmony.sh node-addon-api
./harmony.sh runtime-deps
./harmony.sh deps
./harmony.sh qt
./harmony.sh qt-addons
./harmony.sh tdesktop
./harmony.sh stage
```

The scripts resolve the repository root from their own location, so they can
also be executed directly from any working directory.

`BUILD_TYPE` selects the CMake configuration. Telegram defaults to `Debug`;
Qt and dependencies default to `Release`. `OPT_LEVEL` overrides the C and C++
optimization level across Telegram, Qt, Qt add-ons, and dependencies:

```bash
OPT_LEVEL=2 ./harmony.sh tdesktop
BUILD_TYPE=RelWithDebInfo OPT_LEVEL=2 ./harmony.sh tdesktop
OPT_LEVEL=2 FORCE=1 ./harmony.sh deps
```

Accepted values are `0`, `1`, `2`, `3`, `s`, `z`, `g`, and `fast`. Values with
an `O` prefix, such as `O2` and `-O2`, are also accepted. Use `FORCE=1` when
changing optimization for dependencies built by Make or custom configure
scripts, because those build systems do not reliably detect flag changes.
