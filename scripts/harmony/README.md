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
