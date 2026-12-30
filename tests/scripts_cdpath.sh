#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
# SPDX-License-Identifier: MIT

set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

# Trap dir mirrors `scripts` so a relative `cd "scripts/.."` resolves there if CDPATH is honored.
mkdir -p "$fixture/cdpath-trap/scripts" "$fixture/bin"
mkdir -p "$fixture/repo/scripts" "$fixture/repo/native/src" "$fixture/repo/native/tests"
mkdir -p "$fixture/repo/addons/device_power/bin/native"
cp "$repo_root"/scripts/{build_native,check,check_gdextension_reload,check_godot_lib,run_tests,smoke_native}.sh \
	"$fixture/repo/scripts/"

# Stub Godot records the --path argument it receives so we verify REPO_ROOT cleanly.
cat >"$fixture/bin/fake-godot" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "--headless" && "${2:-}" == "--version" ]]; then
	echo "4.8.0.stable"
	exit 0
fi
if [[ "$*" == *"--path "* ]]; then
	printf '%s\n' "$*" >>"$GODOT_LOG"
fi
if [[ "$*" == *"--script res://tests/reload_native.gd"* ]]; then
	echo "reload check: editor open, reload and quit without a crash"
fi
SH
chmod +x "$fixture/bin/fake-godot"

# Stub g++ fails cleanly with a recognizable path check so build_native.sh needs no scons/SDK.
cat >"$fixture/bin/g++" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
for arg in "$@"; do
	if [[ "$arg" == "native/src/power_status.cpp" ]]; then
		test -f "$arg"
		printf '%s\n' "$PWD" >"$BUILD_NATIVE_PWD"
		exit 99
	fi
done
exit 1
SH
chmod +x "$fixture/bin/g++"

touch "$fixture/repo/native/src/power_status.cpp" "$fixture/repo/native/tests/test_power_status.cpp"
printf '[configuration]\ncompatibility_minimum = "4.7"\n' \
	>"$fixture/repo/addons/device_power/bin/native/device_power_native.gdextension"

cd "$fixture/repo"
export GODOT="$fixture/bin/fake-godot"
export GODOT_LOG="$fixture/godot.log"
export BUILD_NATIVE_PWD="$fixture/build-native.pwd"
real_repo="$(pwd)"

# 1. build_native.sh must resolve the real repo root before compiling the mapping test.
rm -f "$BUILD_NATIVE_PWD"
status=0
CDPATH="$fixture/cdpath-trap" PATH="$fixture/bin:$PATH" bash scripts/build_native.sh >/dev/null 2>&1 || status=$?
if [[ "$status" -ne 99 || ! -f "$BUILD_NATIVE_PWD" || "$(cat "$BUILD_NATIVE_PWD")" != "$real_repo" ]]; then
	echo "build_native.sh honored CDPATH (status=$status, pwd=$(cat "$BUILD_NATIVE_PWD" 2>/dev/null || echo missing))" >&2
	exit 1
fi

# 2. run_tests.sh, smoke_native.sh, check_gdextension_reload.sh must pass the real repo root to Godot.
for script in run_tests.sh smoke_native.sh check_gdextension_reload.sh; do
	: >"$GODOT_LOG"
	CDPATH="$fixture/cdpath-trap" bash "scripts/$script" >/dev/null
	if ! grep -Fq -- "--path $real_repo" "$GODOT_LOG" || grep -Fq "cdpath-trap" "$GODOT_LOG"; then
		echo "$script honored CDPATH: $(cat "$GODOT_LOG")" >&2
		exit 1
	fi
done

# 3. check.sh must resolve the real repo root when checking usage or invoking tests.
: >"$GODOT_LOG"
CDPATH="$fixture/cdpath-trap" bash scripts/check.sh tests >/dev/null
if ! grep -Fq -- "--path $real_repo" "$GODOT_LOG" || grep -Fq "cdpath-trap" "$GODOT_LOG"; then
	echo "check.sh honored CDPATH: $(cat "$GODOT_LOG")" >&2
	exit 1
fi

# 4. check_godot_lib.sh must resolve the real repo root before creating build/godot-lib.
cat >"$fixture/bin/curl" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
out=""
while [[ $# -gt 0 ]]; do
	if [[ "$1" == "-o" ]]; then
		out="$2"
		shift 2
	else
		shift
	fi
done
printf '%s\n' "$out" >"$CURL_OUT"
exit 88
SH
chmod +x "$fixture/bin/curl"
cat >"$fixture/bin/sleep" <<'SH'
#!/usr/bin/env bash
exit 0
SH
chmod +x "$fixture/bin/sleep"
export CURL_OUT="$fixture/curl.out"
rm -f "$CURL_OUT"
status=0
CDPATH="$fixture/cdpath-trap" PATH="$fixture/bin:$PATH" bash scripts/check_godot_lib.sh >/dev/null 2>&1 || status=$?
if [[ "$status" -ne 1 || ! -f "$CURL_OUT" ]] || [[ "$(cat "$CURL_OUT")" != "$real_repo/build/godot-lib/"* ]]; then
	echo "check_godot_lib.sh honored CDPATH (status=$status, out=$(cat "$CURL_OUT" 2>/dev/null || echo missing))" >&2
	exit 1
fi

echo "scripts ignore inherited CDPATH ok"
