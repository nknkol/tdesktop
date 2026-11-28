#!/usr/bin/env bash
#
# Shared host tool resolution for the HarmonyOS build scripts.
#
# Ninja comes from an SDK build-tools directory, so a build does not depend on
# a separately installed ninja or on a depot_tools wrapper earlier in PATH.
#
# Ninja older than 1.13 is not used: 1.12 removes .ninja_log when it runs with
# -n, which silently turns the next real build into a full rebuild.
#
# CMake stays the host cmake from PATH: the SDK ships CMake 3.28, while this
# project requires 3.31. Keep the two roles separate instead of putting the SDK
# build-tools directory first in PATH, which would shadow the host cmake.

harmony_ninja_version_at_least() {
	local ninja="$1"
	local minimum="$2"
	local version
	version="$("$ninja" --version 2>/dev/null || true)"
	[[ -n "$version" ]] || return 1
	[[ "$(printf '%s\n%s\n' "$minimum" "$version" | sort -V | head -n 1)" == "$minimum" ]]
}

harmony_sdk_ninja() {
	local sdk="${1:-${OHOS_SDK_ROOT:-}}"
	local candidates=()
	local clt candidate path_ninja
	for clt in /data/service/hnp/hmos-clt.org/hmos-clt_*/sdk/default/openharmony; do
		[[ -x "$clt/native/build-tools/cmake/bin/ninja" ]] \
			&& candidates+=("$clt/native/build-tools/cmake/bin/ninja")
	done
	if [[ -n "$sdk" && -x "$sdk/native/build-tools/cmake/bin/ninja" ]]; then
		candidates+=("$sdk/native/build-tools/cmake/bin/ninja")
	fi
	path_ninja="$(command -v ninja || true)"
	if [[ -n "$path_ninja" ]]; then
		candidates+=("$path_ninja")
	fi
	for candidate in "${candidates[@]}"; do
		if harmony_ninja_version_at_least "$candidate" 1.13; then
			printf '%s\n' "$candidate"
			return 0
		fi
	done
	return 1
}

harmony_host_tools_init() {
	local host_tools_root="${1:-}"
	if [[ -n "$host_tools_root" && -d "$host_tools_root/bin" ]]; then
		export PATH="$host_tools_root/bin:$PATH"
	fi
	if ! HARMONY_NINJA="$(harmony_sdk_ninja)"; then
		HARMONY_NINJA="$(command -v ninja || true)"
	fi
	HARMONY_CMAKE="$(command -v cmake || true)"
	export HARMONY_CMAKE HARMONY_NINJA
}
