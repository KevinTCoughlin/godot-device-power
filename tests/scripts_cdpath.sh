#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
# SPDX-License-Identifier: MIT

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

mkdir -p "$fixture/repo/scripts" "$fixture/repo/tests" "$fixture/trap/scripts" "$fixture/bin"
for script in \
	build_native.sh \
	check.sh \
	check_gdextension_reload.sh \
	check_godot_lib.sh \
	run_tests.sh \
	smoke_native.sh; do
	cp "$repo_root/scripts/$script" "$fixture/repo/scripts/$script"
	chmod +x "$fixture/repo/scripts/$script"
done

# Stub external tools so every script runs deterministically and offline.
cat >"$fixture/bin/godot" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
for arg in "$@"; do
	if [[ "$arg" == "--version" ]]; then
		echo "4.8.0.stable"
		exit 0
	fi
done
if [[ "$*" == *"--path "* ]]; then
	path_arg=""
	prev=""
	for arg in "$@"; do
		if [[ "$prev" == "--path" ]]; then
			path_arg="$arg"
			break
		fi
		prev="$arg"
	done
	printf '%s\n' "$path_arg" >"$GODOT_PATH_LOG"
fi
if [[ "$*" == *"--script res://tests/reload_native.gd"* ]]; then
	echo "reload check: editor open, reload and quit without a crash"
fi
SH
chmod +x "$fixture/bin/godot"

cat >"$fixture/bin/curl" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
out=""
prev=""
for arg in "$@"; do
	if [[ "$prev" == "-o" ]]; then
		out="$arg"
		break
	fi
	prev="$arg"
done
printf '%s\n' "$out" >"$CURL_OUT_LOG"
exit 1
SH
chmod +x "$fixture/bin/curl"

cat >"$fixture/bin/g++" <<'SH'
#!/usr/bin/env bash
exit 1
SH
chmod +x "$fixture/bin/g++"
cp "$fixture/bin/g++" "$fixture/bin/clang++"

cat >"$fixture/bin/sleep" <<'SH'
#!/usr/bin/env bash
exit 0
SH
chmod +x "$fixture/bin/sleep"

# Place a decoy marker in the trap directory so any misresolution is obvious.
touch "$fixture/trap/TRAP_DIR"

export CDPATH="$fixture/trap"
export PATH="$fixture/bin:$PATH"
export GODOT="$fixture/bin/godot"
export GODOT_PATH_LOG="$fixture/godot-path.log"
export CURL_OUT_LOG="$fixture/curl-out.log"

cd "$fixture/repo"
expected_root="$(pwd)"

assert_no_trap() {
	local label="$1" output="$2"
	if [[ "$output" == *"$fixture/trap"* ]]; then
		echo "FAIL: $label resolved REPO_ROOT via CDPATH trap: $output" >&2
		exit 1
	fi
}

# 1. check.sh
set +e
out="$(bash scripts/check.sh -h 2>&1)"
status=$?
set -e
assert_no_trap "check.sh" "$out"
if [[ "$status" -ne 0 ]]; then
	echo "FAIL: check.sh -h exited $status: $out" >&2
	exit 1
fi
grep -q "scripts/check.sh format" <<<"$out" || {
	echo "FAIL: check.sh -h did not print usage: $out" >&2
	exit 1
}

# 2. run_tests.sh
: >"$GODOT_PATH_LOG"
out="$(bash scripts/run_tests.sh 2>&1)"
assert_no_trap "run_tests.sh" "$out"
got_path="$(cat "$GODOT_PATH_LOG")"
if [[ "$got_path" != "$expected_root" ]]; then
	echo "FAIL: run_tests.sh passed --path '$got_path', expected '$expected_root'" >&2
	exit 1
fi

# 3. smoke_native.sh
: >"$GODOT_PATH_LOG"
out="$(bash scripts/smoke_native.sh 2>&1)"
assert_no_trap "smoke_native.sh" "$out"
got_path="$(cat "$GODOT_PATH_LOG")"
if [[ "$got_path" != "$expected_root" ]]; then
	echo "FAIL: smoke_native.sh passed --path '$got_path', expected '$expected_root'" >&2
	exit 1
fi

# 4. check_gdextension_reload.sh
mkdir -p "$fixture/repo/addons/device_power/bin/native"
printf '[configuration]\ncompatibility_minimum = "4.7"\nreloadable = true\n' \
	>"$fixture/repo/addons/device_power/bin/native/device_power_native.gdextension"
: >"$GODOT_PATH_LOG"
out="$(bash scripts/check_gdextension_reload.sh 2>&1)"
assert_no_trap "check_gdextension_reload.sh" "$out"
got_path="$(cat "$GODOT_PATH_LOG")"
if [[ "$got_path" != "$expected_root" ]]; then
	echo "FAIL: check_gdextension_reload.sh passed --path '$got_path', expected '$expected_root'" >&2
	exit 1
fi

# 5. build_native.sh
mkdir -p "$fixture/repo/native/src" "$fixture/repo/native/tests"
# Only check that build_native.sh stays inside the real repo root instead of
# switching into the CDPATH trap directory (g++ fails fast and cleanly).
set +e
out="$(PATH="$fixture/bin:/usr/bin:/bin" bash scripts/build_native.sh 2>&1)"
status=$?
set -e
assert_no_trap "build_native.sh" "$out"
if [[ "$status" -eq 0 ]]; then
	echo "FAIL: build_native.sh unexpectedly succeeded with failing g++ stub" >&2
	exit 1
fi
# Ensure build_native.sh actually reached the power-status mapping step inside repo root.
if [[ "$out" != *"power-status mapping"* ]]; then
	echo "FAIL: build_native.sh did not reach mapping step: $out" >&2
	exit 1
fi

# 6. check_godot_lib.sh
: >"$CURL_OUT_LOG"
set +e
out="$(bash scripts/check_godot_lib.sh 2>&1)"
status=$?
set -e
assert_no_trap "check_godot_lib.sh" "$out"
got_out="$(cat "$CURL_OUT_LOG")"
if [[ "$status" -eq 0 || "$got_out" != "$expected_root/build/godot-lib/"* ]]; then
	echo "FAIL: check_godot_lib.sh wrote to '$got_out', expected under '$expected_root/build/godot-lib/'" >&2
	exit 1
fi

echo "scripts CDPATH isolation ok"
