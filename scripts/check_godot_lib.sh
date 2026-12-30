#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
#
# Compiles the Android plugin against org.godotengine:godot:4.7.2.stable from
# Maven Central, the oldest engine the addon supports. The default build pin
# is 4.8.0.stable; this does not change what a release archive ships.
#
# The download is checked against the SHA-512 pinned below, which is the
# digest Maven Central publishes as godot-4.7.2.stable.aar.sha512. The same
# digest is in the 4.7.2-stable release's SHA512-SUMS.txt for
# godot-lib.4.7.2.stable.template_release.aar. The checksum file is
# downloaded too, and the pin has to match it.
#
# GitHub-hosted runners are often answered HTTP 429 by repo1.maven.org. The
# same coordinate is fetched from the Apache redirector and from Google's
# Maven Central mirror when that happens. Whichever host answers, the pin
# still has to match.

set -euo pipefail
# Ignore an inherited CDPATH when resolving the repository root and download dir.
unset CDPATH

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

AAR_NAME="godot-4.7.2.stable.aar"
# godot-4.7.2.stable.aar.sha512 on Maven Central.
EXPECTED_SHA512="516c28a508dd384313764c43e4e9343f7b5f48c2e55426f8693ed68e0d09b3d8629f17cc4ac8b27b806159b185dff5ec89709a6b50f16443bcebf2f691b446c8"
# Canonical Maven Central, then hosts that serve the same repository.
BASES=(
	"https://repo1.maven.org/maven2/org/godotengine/godot/4.7.2.stable"
	"https://repo.maven.apache.org/maven2/org/godotengine/godot/4.7.2.stable"
	"https://maven-central.storage-download.googleapis.com/maven2/org/godotengine/godot/4.7.2.stable"
)

dest="${REPO_ROOT}/build/godot-lib"
mkdir -p "$dest"

fetch() {
	local url="$1" out="$2" attempt
	for attempt in 1 2; do
		if curl --proto '=https' --tlsv1.2 -fL --connect-timeout 20 --max-time 300 \
			-A "godot-device-power/check_godot_lib" \
			-o "$out" "$url"; then
			return 0
		fi
		echo "Download failed (attempt ${attempt}): ${url}" >&2
		sleep $((attempt * 3))
	done
	return 1
}

fetch_one() {
	local name="$1" out="$2" base
	for base in "${BASES[@]}"; do
		echo "Fetching ${name} from ${base}"
		if fetch "${base}/${name}" "$out"; then
			return 0
		fi
	done
	echo "Could not download ${name}." >&2
	return 1
}

fetch_one "${AAR_NAME}.sha512" "${dest}/${AAR_NAME}.sha512"
published="$(tr -d '[:space:]' < "${dest}/${AAR_NAME}.sha512")"
if [[ "$published" != "$EXPECTED_SHA512" ]]; then
	echo "The published ${AAR_NAME}.sha512 does not match the pinned digest." >&2
	exit 1
fi

if [[ ! -f "${dest}/${AAR_NAME}" ]] || ! (cd "$dest" && printf '%s  %s\n' "$EXPECTED_SHA512" "$AAR_NAME" | sha512sum -c --status -); then
	echo "Downloading ${AAR_NAME}"
	fetch_one "$AAR_NAME" "${dest}/${AAR_NAME}"
fi

(cd "$dest" && printf '%s  %s\n' "$EXPECTED_SHA512" "$AAR_NAME" | sha512sum -c -)

GODOT_LIB_AAR="${dest}/${AAR_NAME}" "${REPO_ROOT}/scripts/build_android.sh" build
