#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
# SPDX-License-Identifier: MIT

set -euo pipefail
unset ZIP ZIPOPT UNZIP UNZIPOPT ZIPINFO ZIPINFOOPT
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

# Invalid invocations must not replace an earlier package output directory.
mkdir dist
: >dist/previous-build
reject_args() {
	local status=0
	SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh "$@" >package.log 2>&1 || status=$?
	if [[ "$status" -ne 2 || ! -f dist/previous-build ]]; then
		echo "Invalid package arguments were not rejected before staging (status: $status)" >&2
		return 1
	fi
}
reject_args 1.2.3 extra
reject_args ""

(umask 022; SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh 1.2.3 >/dev/null)
mkdir baseline
cp dist/*.zip baseline/
# Temporary files must stay accessible when write_zip changes directories.
TMPDIR=. SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh >/dev/null
for archive in baseline/*.zip; do
	cmp "$archive" "dist/${archive##*/}"
done

(umask 077; SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh >/dev/null)
for archive in baseline/*.zip; do
	if ! cmp -s "$archive" "dist/${archive##*/}"; then
		echo "${archive##*/} changed when built with a different umask" >&2
		exit 1
	fi
done

# Simulate source trees checked out or built under umask 002 (group-writable)
# and umask 077 (owner-only): cp -a must not leak those modes into the ZIPs.
chmod -R u=rwX,g=rwX,o=rX addons/device_power README.md LICENSE CHANGELOG.md
SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh >/dev/null
for archive in baseline/*.zip; do
	if ! cmp -s "$archive" "dist/${archive##*/}"; then
		echo "${archive##*/} changed when source files had umask 002 permissions" >&2
		exit 1
	fi
done

chmod -R u=rwX,go= addons/device_power README.md LICENSE CHANGELOG.md
(umask 077; SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh >/dev/null)
for archive in baseline/*.zip; do
	if ! cmp -s "$archive" "dist/${archive##*/}"; then
		echo "${archive##*/} changed when source files had umask 077 permissions" >&2
		exit 1
	fi
done

# Ignore Info-ZIP defaults from the caller (e.g. -D omits directory entries).
for option in ZIP ZIPOPT; do
	env "$option=-D" SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh >/dev/null
	for archive in baseline/*.zip; do
		if ! cmp -s "$archive" "dist/${archive##*/}"; then
			echo "${archive##*/} changed when $option was set" >&2
			exit 1
		fi
	done
done

# Ignore Info-ZIP unzip/zipinfo defaults from the caller during verification.
for pair in UNZIP=-Z UNZIPOPT=-Z ZIPINFO=-q ZIPINFOOPT=-q; do
	env "$pair" SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh >/dev/null
	for archive in baseline/*.zip; do
		if ! cmp -s "$archive" "dist/${archive##*/}"; then
			echo "${archive##*/} changed when ${pair%%=*} was set" >&2
			exit 1
		fi
	done
done

# Ignore an inherited CDPATH when resolving the repo root and staging paths.
mkdir -p "$fixture/cdpath-trap/scripts" "$fixture/cdpath-trap/dist"
CDPATH="$fixture/cdpath-trap" SOURCE_DATE_EPOCH=1700000000 bash scripts/package.sh >/dev/null
for archive in baseline/*.zip; do
	if ! cmp -s "$archive" "dist/${archive##*/}"; then
		echo "${archive##*/} changed when CDPATH was set" >&2
		exit 1
	fi
done

python3 - dist/godot-device-power-1.2.3.zip dist/godot-device-power-1.2.3-asset-store.zip <<'PY'
import stat
import sys
import zipfile

expected = (2023, 11, 14, 22, 13, 20)
for path in sys.argv[1:]:
    with zipfile.ZipFile(path) as archive:
        for info in archive.infolist():
            if info.date_time != expected:
                raise SystemExit(f"{path}: {info.filename} had timestamp {info.date_time}, expected {expected}")
            mode = stat.S_IMODE(info.external_attr >> 16)
            expected_mode = 0o755 if info.is_dir() else 0o644
            if mode != expected_mode:
                raise SystemExit(
                    f"{path}: {info.filename} had mode {oct(mode)}, expected {oct(expected_mode)}"
                )
PY
cd dist
sha256sum -c -- *.zip.sha256
