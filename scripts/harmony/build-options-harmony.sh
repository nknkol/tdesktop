#!/usr/bin/env bash

setup_harmony_build_options() {
	local default_build_type="$1"
	local value="${OPT_LEVEL:-}"

	BUILD_TYPE="${BUILD_TYPE:-$default_build_type}"
	OPT_FLAG=""
	CMAKE_OPTIMIZATION_ARGS=()

	case "$BUILD_TYPE" in
	Debug)
		MESON_BUILD_TYPE="debug"
		;;
	Release)
		MESON_BUILD_TYPE="release"
		;;
	RelWithDebInfo)
		MESON_BUILD_TYPE="debugoptimized"
		;;
	MinSizeRel)
		MESON_BUILD_TYPE="minsize"
		;;
	*)
		MESON_BUILD_TYPE="${MESON_BUILD_TYPE:-release}"
		;;
	esac

	if [[ -z "$value" ]]; then
		HARMONY_BUILD_OPTIONS_SIGNATURE="$BUILD_TYPE|default"
		return
	fi

	value="${value#-}"
	value="${value#O}"
	case "$value" in
	0|1|2|3|s|z|g|fast)
		;;
	*)
		printf 'ERROR: unsupported OPT_LEVEL: %s\n' "$OPT_LEVEL" >&2
		return 1
		;;
	esac

	OPT_LEVEL="$value"
	OPT_FLAG="-O$value"

	local suffix
	local config_flags
	case "$BUILD_TYPE" in
	Debug)
		suffix="DEBUG"
		config_flags="$OPT_FLAG -g"
		;;
	Release)
		suffix="RELEASE"
		config_flags="$OPT_FLAG -DNDEBUG"
		;;
	RelWithDebInfo)
		suffix="RELWITHDEBINFO"
		config_flags="$OPT_FLAG -g -DNDEBUG"
		;;
	MinSizeRel)
		suffix="MINSIZEREL"
		config_flags="$OPT_FLAG -DNDEBUG"
		;;
	*)
		printf 'ERROR: OPT_LEVEL requires a standard BUILD_TYPE, got: %s\n' \
			"$BUILD_TYPE" >&2
		return 1
		;;
	esac

	CMAKE_OPTIMIZATION_ARGS=(
		"-DCMAKE_C_FLAGS_${suffix}=$config_flags"
		"-DCMAKE_CXX_FLAGS_${suffix}=$config_flags"
	)
	HARMONY_BUILD_OPTIONS_SIGNATURE="$BUILD_TYPE|$OPT_FLAG"
}
