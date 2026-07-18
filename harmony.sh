#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_DIR="$ROOT_DIR/scripts/harmony"

usage() {
	printf '%s\n' \
		'Usage: ./harmony.sh <command> [args...]' \
		'' \
		'Commands:' \
		'  qt-init        Clone/update pinned Qt source checkouts and apply Qt patches.' \
		'  submodule-patches Apply HarmonyOS patches to checked-out submodules.' \
		'  node-addon-api Install pinned node-addon-api headers under .build/.' \
		'  runtime-deps   Build source runtime libraries.' \
		'  deps           Build source development dependencies.' \
		'  qt             Build Qt host tools and target Qt base.' \
		'  qt-addons      Build Qt add-on modules.' \
		'  tdesktop       Configure/build Telegram target.' \
		'  stage          Stage native libraries into harmonyos/.' \
		'  hap-project    Refresh Qt-generated scratch project in .build/harmonyos-generated.' \
		'  all            Run qt-init, submodule-patches, node-addon-api, runtime-deps, deps, qt, qt-addons, tdesktop, stage.'
}

command="${1:-}"
if [[ $# -gt 0 ]]; then
	shift
fi

case "$command" in
qt-init)
	exec "$SCRIPT_DIR/init-qt-harmony.sh" "$@"
	;;
submodule-patches)
	exec "$SCRIPT_DIR/apply-submodule-patches-harmony.sh" "$@"
	;;
node-addon-api)
	exec "$SCRIPT_DIR/init-node-addon-api-harmony.sh" "$@"
	;;
runtime-deps)
	exec "$SCRIPT_DIR/build-runtime-deps-harmony.sh" "$@"
	;;
deps)
	exec "$SCRIPT_DIR/build-deps-harmony.sh" "$@"
	;;
qt)
	exec "$SCRIPT_DIR/build-qt-harmony.sh" "$@"
	;;
qt-addons)
	exec "$SCRIPT_DIR/build-qt-addons-harmony.sh" "$@"
	;;
tdesktop)
	exec "$SCRIPT_DIR/build-tdesktop-harmony.sh" "$@"
	;;
stage)
	exec "$SCRIPT_DIR/build-telegram-harmony.sh" "$@"
	;;
hap-project)
	exec cmake --build "$ROOT_DIR/.build/build-tdesktop-ohos" --target Telegram_make_hap --parallel "${BUILD_JOBS:-$(nproc 2>/dev/null || echo 4)}"
	;;
all)
	if [[ $# -gt 0 ]]; then
		printf 'The all command does not accept positional args; use env vars such as BUILD_JOBS=20.\n' >&2
		exit 1
	fi
	"$SCRIPT_DIR/init-qt-harmony.sh"
	"$SCRIPT_DIR/apply-submodule-patches-harmony.sh"
	"$SCRIPT_DIR/init-node-addon-api-harmony.sh"
	"$SCRIPT_DIR/build-runtime-deps-harmony.sh" "$@"
	"$SCRIPT_DIR/build-deps-harmony.sh" "$@"
	"$SCRIPT_DIR/build-qt-harmony.sh" "$@"
	"$SCRIPT_DIR/build-qt-addons-harmony.sh" "$@"
	"$SCRIPT_DIR/build-tdesktop-harmony.sh" "$@"
	"$SCRIPT_DIR/build-telegram-harmony.sh" "$@"
	;;
""|-h|--help|help)
	usage
	;;
*)
	printf 'Unknown command: %s\n\n' "$command" >&2
	usage >&2
	exit 1
	;;
esac
