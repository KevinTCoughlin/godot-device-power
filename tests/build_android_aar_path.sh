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
if [[ "$3" != "-PgodotLibAar=$EXPECTED_AAR" ]]; then
	echo "Unexpected Gradle AAR argument: $3" >&2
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
GODOT_LIB_AAR="$relative_aar" bash ../repo/scripts/build_android.sh assemble
GODOT_LIB_AAR="$EXPECTED_AAR" bash ../repo/scripts/build_android.sh assemble
