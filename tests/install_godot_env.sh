#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
# SPDX-License-Identifier: MIT

set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

# Build a real release archive and matching SHA512-SUMS.txt so no network is needed.
release="4.8-stable"
arch="x86_64"
archive="Godot_v${release}_linux.${arch}"
archive_zip="${archive}.zip"
mkdir -p "$fixture/src" "$fixture/bin" "$fixture/dest-dir"
printf '#!/usr/bin/env bash\necho fake-godot\n' >"$fixture/src/$archive"
(cd "$fixture/src" && zip -q "$fixture/$archive_zip" "$archive")

if command -v sha512sum >/dev/null 2>&1; then
	digest="$(sha512sum "$fixture/$archive_zip" | awk '{ print $1 }')"
else
	digest="$(shasum -a 512 "$fixture/$archive_zip" | awk '{ print $1 }')"
fi
printf '%s  %s\n' "$digest" "$archive_zip" >"$fixture/SHA512-SUMS.txt"

curl_marker="$fixture/curl-called"
cat >"$fixture/bin/curl" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
touch "$CURL_MARKER"
out=""
url=""
while [[ $# -gt 0 ]]; do
	case "$1" in
		--output) out="$2"; shift 2 ;;
		--proto|--connect-timeout|--max-time) shift 2 ;;
		--*) shift ;;
		*) url="$1"; shift ;;
	esac
done
case "$url" in
	*/SHA512-SUMS.txt) cp "$FIXTURE_SUMS" "$out" ;;
	*"$FIXTURE_ZIP_NAME") cp "$FIXTURE_ZIP" "$out" ;;
	*) echo "unexpected curl URL: $url" >&2; exit 1 ;;
esac
SH
chmod +x "$fixture/bin/curl"

export PATH="$fixture/bin:$PATH"
export CURL_MARKER="$curl_marker"
export FIXTURE_SUMS="$fixture/SHA512-SUMS.txt"
export FIXTURE_ZIP="$fixture/$archive_zip"
export FIXTURE_ZIP_NAME="$archive_zip"

# Empty DEST and directory DEST must fail with exit 2 before calling curl.
for bad_dest in "" "$fixture/dest-dir"; do
	rm -f "$curl_marker"
	status=0
	bash "$repo_root/scripts/install_godot.sh" "$release" "$bad_dest" "$arch" >"$fixture/err.log" 2>&1 || status=$?
	if [[ "$status" -ne 2 || -e "$curl_marker" ]]; then
		echo "Expected exit 2 before download for DEST='$bad_dest' (got exit $status)" >&2
		cat "$fixture/err.log" >&2 || true
		exit 1
	fi
done

# Inherited Info-ZIP defaults must not break extraction.
for pair in UNZIP=-Z UNZIPOPT=-Z ZIPINFO=-q ZIPINFOOPT=-q; do
	out_bin="$fixture/godot-${pair%%=*}"
	env "$pair" bash "$repo_root/scripts/install_godot.sh" "$release" "$out_bin" "$arch" >/dev/null
	if [[ ! -x "$out_bin" ]]; then
		echo "Expected executable Godot binary at $out_bin when ${pair%%=*} was set" >&2
		exit 1
	fi
done

echo "install_godot_env ok"
