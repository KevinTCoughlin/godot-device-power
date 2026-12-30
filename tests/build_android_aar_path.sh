#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
# SPDX-License-Identifier: MIT

set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

cd "$fixture"
mkdir -p repo/{scripts,android-plugin} caller/fixtures
cp "$repo_root/scripts/build_android.sh" repo/scripts/
# Check the exact Gradle property without starting Gradle or using an SDK.
cat >repo/android-plugin/gradlew <<'SH'
#!/usr/bin/env bash
set -euo pipefail
touch "$GRADLE_MARKER"
if [[ "$3" != "-PgodotLibAar=$EXPECTED_AAR" ]]; then
	echo "Unexpected Gradle AAR argument: $3" >&2
	exit 1
fi
if [[ "${*:4}" != "$EXPECTED_TASKS" ]]; then
	echo "Unexpected Gradle tasks: ${*:4}" >&2
	exit 1
fi
mkdir -p ../addons/device_power/bin/{debug,release}
touch ../addons/device_power/bin/{debug/device_power-debug.aar,release/device_power-release.aar}
SH
chmod +x repo/android-plugin/gradlew

cd caller
relative_aar='fixtures/Godot library.aar'
touch "$relative_aar"
export EXPECTED_AAR="$PWD/$relative_aar"
export GRADLE_MARKER="$fixture/gradle-started"

expect_usage_error() {
	rm -f "$GRADLE_MARKER"
	local status=0
	GODOT_LIB_AAR="$relative_aar" bash ../repo/scripts/build_android.sh "$@" || status=$?
	if [[ "$status" -ne 2 || -e "$GRADLE_MARKER" ]]; then
		printf 'Expected usage error before Gradle (exit %s) for:' "$status" >&2
		printf ' %q' "$@" >&2
		printf '\n' >&2
		exit 1
	fi
}

export EXPECTED_TASKS='assembleDebug assembleRelease'
expect_usage_error assemble extra
export EXPECTED_TASKS=build
expect_usage_error ''
expect_usage_error unknown
GODOT_LIB_AAR="$relative_aar" bash ../repo/scripts/build_android.sh
GODOT_LIB_AAR="$relative_aar" bash ../repo/scripts/build_android.sh build

export EXPECTED_TASKS='assembleDebug assembleRelease'
GODOT_LIB_AAR="$relative_aar" bash ../repo/scripts/build_android.sh assemble
GODOT_LIB_AAR="$EXPECTED_AAR" bash ../repo/scripts/build_android.sh assemble

# Ignore an inherited CDPATH when resolving the repository root.
cd "$fixture/repo"
mkdir -p "$fixture/cdpath-trap/scripts"
export EXPECTED_TASKS=build
CDPATH="$fixture/cdpath-trap" GODOT_LIB_AAR="$EXPECTED_AAR" bash scripts/build_android.sh build

# Windows drive-letter paths are already absolute and must not be prefixed with PWD.
case "$(uname -s)" in
	MINGW* | MSYS* | CYGWIN*) ;;
	*)
		cd "$fixture/caller"
		mkdir -p 'C:/fixtures'
		win_slash_aar='C:/fixtures/Godot library.aar'
		win_backslash_aar='C:\fixtures\Godot library.aar'
		touch "$win_slash_aar" "$win_backslash_aar"
		export EXPECTED_TASKS=build
		EXPECTED_AAR="$win_slash_aar" GODOT_LIB_AAR="$win_slash_aar" \
			bash ../repo/scripts/build_android.sh build
		EXPECTED_AAR="$win_backslash_aar" GODOT_LIB_AAR="$win_backslash_aar" \
			bash ../repo/scripts/build_android.sh build
		;;
esac
