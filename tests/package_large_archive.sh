#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
# SPDX-License-Identifier: MIT

set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

cd "$fixture"
mkdir -p scripts addons/device_power/bin/{debug,release}
cp "$repo_root/scripts/package.sh" scripts/
mkdir addons/device_power/fixtures
printf 'version="1.2.3"\n' >addons/device_power/plugin.cfg
touch README.md LICENSE CHANGELOG.md
touch addons/device_power/{icon.png,LICENSE,device_power.gd,export_plugin.gd}
touch addons/device_power/bin/{debug/device_power-debug.aar,release/device_power-release.aar}

# The required entries near the top must be found even when the rest of
# the ZIP listing is much larger than a pipe buffer.
printf -v padding '%0120d' 0
for ((i = 0; i < 1024; i++)); do
	: >"addons/device_power/fixtures/${padding}-${i}"
done

(umask 022; SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh >/dev/null)
mkdir baseline
cp dist/*.zip baseline/
(umask 077; SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh >/dev/null)
for archive in baseline/*.zip; do
	if ! cmp -s "$archive" "dist/${archive##*/}"; then
		echo "${archive##*/} changed when built with a different umask" >&2
		exit 1
	fi
done

python3 - dist/godot-device-power-1.2.3.zip dist/godot-device-power-1.2.3-asset-store.zip <<'PY'
import sys
import zipfile

expected = (2023, 11, 14, 22, 13, 20)
for path in sys.argv[1:]:
    with zipfile.ZipFile(path) as archive:
        for info in archive.infolist():
            if info.date_time != expected:
                raise SystemExit(f"{path}: {info.filename} had timestamp {info.date_time}, expected {expected}")
PY
cd dist
sha256sum -c -- *.zip.sha256
