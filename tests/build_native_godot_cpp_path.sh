#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
# SPDX-License-Identifier: MIT
#
# Regression check: scripts/build_native.sh must resolve a relative GODOT_CPP
# override from the caller's working directory before changing directories.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

mkdir -p "$fixture/repo/scripts" "$fixture/repo/native/src" "$fixture/repo/native/tests"
mkdir -p "$fixture/caller/godot cpp dir" "$fixture/bin"
cp "$repo_root/scripts/build_native.sh" "$fixture/repo/scripts/build_native.sh"
chmod +x "$fixture/repo/scripts/build_native.sh"
touch "$fixture/caller/godot cpp dir/SConstruct"

# Stub host C++ compiler so the mapping test step completes offline.
cat >"$fixture/bin/g++" <<'SH'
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
printf '#!/usr/bin/env bash\nexit 0\n' >"$out"
chmod +x "$out"
SH
chmod +x "$fixture/bin/g++"

# Record any git clone destination instead of touching the network.
cat >"$fixture/bin/git" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "${@: -1}" >"$GIT_CLONE_LOG"
exit 1
SH
chmod +x "$fixture/bin/git"

# Verify GODOT_CPP passed to scons after build_native.sh changes into native/.
cat >"$fixture/bin/scons" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "${GODOT_CPP:-}" >"$SCONS_GODOT_CPP_LOG"
if [[ ! -f "${GODOT_CPP:-}/SConstruct" ]]; then
	echo "scons could not find ${GODOT_CPP:-}/SConstruct from $PWD" >&2
	exit 1
fi
mkdir -p bin
case "$(uname -s)" in
	Darwin)
		touch bin/libdevice_power.macos.template_debug.universal.dylib
		touch bin/libdevice_power.macos.template_release.universal.dylib
		;;
	*)
		touch bin/libdevice_power.linux.template_debug.x86_64.so
		touch bin/libdevice_power.linux.template_release.x86_64.so
		;;
esac
SH
chmod +x "$fixture/bin/scons"

# Stub Linux cross-compiler check so this test also runs cleanly on Linux.
cat >"$fixture/bin/x86_64-w64-mingw32-g++" <<'SH'
#!/usr/bin/env bash
exit 0
SH
chmod +x "$fixture/bin/x86_64-w64-mingw32-g++"

export PATH="$fixture/bin:$PATH"
export GIT_CLONE_LOG="$fixture/git-clone.log"
export SCONS_GODOT_CPP_LOG="$fixture/scons-godot-cpp.log"

cd "$fixture/caller"
expected_existing="$PWD/godot cpp dir"
expected_missing="$PWD/missing godot cpp"

# 1. Existing relative GODOT_CPP from a different working directory.
: >"$GIT_CLONE_LOG"
: >"$SCONS_GODOT_CPP_LOG"
GODOT_CPP="godot cpp dir" bash "$fixture/repo/scripts/build_native.sh" >/dev/null
if [[ -s "$GIT_CLONE_LOG" ]]; then
	echo "FAIL: build_native.sh tried to clone to '$(cat "$GIT_CLONE_LOG")' instead of using '$expected_existing'" >&2
	exit 1
fi
got_cpp="$(cat "$SCONS_GODOT_CPP_LOG")"
if [[ "$got_cpp" != "$expected_existing" ]]; then
	echo "FAIL: scons received GODOT_CPP='$got_cpp', expected '$expected_existing'" >&2
	exit 1
fi

# 2. Missing relative GODOT_CPP must clone relative to caller's directory.
: >"$GIT_CLONE_LOG"
set +e
GODOT_CPP="missing godot cpp" bash "$fixture/repo/scripts/build_native.sh" >/dev/null 2>&1
status=$?
set -e
if [[ "$status" -eq 0 ]]; then
	echo "FAIL: build_native.sh unexpectedly succeeded with stubbed git clone" >&2
	exit 1
fi
got_clone="$(cat "$GIT_CLONE_LOG")"
if [[ "$got_clone" != "$expected_missing" ]]; then
	echo "FAIL: git clone target was '$got_clone', expected '$expected_missing'" >&2
	exit 1
fi

# 3. Absolute GODOT_CPP continues to work unchanged.
: >"$GIT_CLONE_LOG"
: >"$SCONS_GODOT_CPP_LOG"
GODOT_CPP="$expected_existing" bash "$fixture/repo/scripts/build_native.sh" >/dev/null
if [[ -s "$GIT_CLONE_LOG" ]]; then
	echo "FAIL: build_native.sh unexpectedly invoked git clone for absolute GODOT_CPP" >&2
	exit 1
fi
got_cpp="$(cat "$SCONS_GODOT_CPP_LOG")"
if [[ "$got_cpp" != "$expected_existing" ]]; then
	echo "FAIL: scons received GODOT_CPP='$got_cpp', expected '$expected_existing'" >&2
	exit 1
fi

echo "build_native GODOT_CPP path resolution ok"
