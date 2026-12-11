#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
#
# Compiles the Android plugin against org.godotengine:godot:4.8.0.stable from
# Maven Central. The default build pin stays 4.7.2.stable; this does not
# change what a release archive ships.
#
# The download is checked against the SHA-512 pinned below, which is the
# digest Maven Central publishes as godot-4.8.0.stable.aar.sha512 (published
# 2026-12-10). The same digest is in the 4.8-stable release's SHA512-SUMS.txt
# for godot-lib.4.8.stable.template_release.aar. The checksum file is
# downloaded too, and the pin has to match it.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

AAR_NAME="godot-4.8.0.stable.aar"
# godot-4.8.0.stable.aar.sha512 on Maven Central.
EXPECTED_SHA512="bcde24ad6eb66cf08f97c8761af44d56f65a1878ebe9a891d5854dc7ae0f269238fb04ab6db53d8e65f120f901ce0ede9ac4bd56bcbbeafa9621e4e42f629cd9"
BASE="https://repo1.maven.org/maven2/org/godotengine/godot/4.8.0.stable"

dest="${REPO_ROOT}/build/godot-lib"
mkdir -p "$dest"

curl -fsSL --retry 5 --retry-delay 2 -o "${dest}/${AAR_NAME}.sha512" "${BASE}/${AAR_NAME}.sha512"
published="$(tr -d '[:space:]' < "${dest}/${AAR_NAME}.sha512")"
if [[ "$published" != "$EXPECTED_SHA512" ]]; then
	echo "Maven Central's ${AAR_NAME}.sha512 does not match the pinned digest." >&2
	exit 1
fi

if [[ ! -f "${dest}/${AAR_NAME}" ]] || ! (cd "$dest" && printf '%s  %s\n' "$EXPECTED_SHA512" "$AAR_NAME" | sha512sum -c --status -); then
	echo "Downloading ${AAR_NAME}"
	curl -fL --retry 5 --retry-delay 2 -o "${dest}/${AAR_NAME}" "${BASE}/${AAR_NAME}"
fi

(cd "$dest" && printf '%s  %s\n' "$EXPECTED_SHA512" "$AAR_NAME" | sha512sum -c -)

GODOT_LIB_AAR="${dest}/${AAR_NAME}" "${REPO_ROOT}/scripts/build_android.sh" build
