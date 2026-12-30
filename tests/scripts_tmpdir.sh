#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
# SPDX-License-Identifier: MIT
#
# Regression check: scripts that change into REPO_ROOT before calling mktemp
# must anchor a relative TMPDIR to the caller's working directory first.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

mkdir -p "$fixture/repo/scripts" "$fixture/repo/native/src" "$fixture/repo/native/tests"
mkdir -p "$fixture/repo/addons/device_power/bin/native"
mkdir -p "$fixture/caller/rel tmp" "$fixture/bin"

for script in \
	build_native.sh \
	check.sh \
	check_gdextension_reload.sh \
	smoke_native.sh; do
	cp "$repo_root/scripts/$script" "$fixture/repo/scripts/$script"
	chmod +x "$fixture/repo/scripts/$script"
done

touch "$fixture/repo/project.godot"
printf '[configuration]\ncompatibility_minimum = "4.7"\n' \
	>"$fixture/repo/addons/device_power/bin/native/device_power_native.gdextension"

real_mktemp="$(command -v mktemp)"
cat >"$fixture/bin/mktemp" <<SH
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "\${TMPDIR:-}" >>"\$MKTEMP_TMPDIR_LOG"
exec "$real_mktemp" "\$@"
SH
chmod +x "$fixture/bin/mktemp"

# Stub external tools so every script runs deterministically and offline.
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
cp "$fixture/bin/g++" "$fixture/bin/clang++"

cat >"$fixture/bin/scons" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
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

cat >"$fixture/bin/x86_64-w64-mingw32-g++" <<'SH'
#!/usr/bin/env bash
exit 0
SH
chmod +x "$fixture/bin/x86_64-w64-mingw32-g++"

cat >"$fixture/bin/godot" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
for arg in "$@"; do
	if [[ "$arg" == "--version" ]]; then
		echo "4.8.0.stable"
		exit 0
	fi
done
if [[ "$*" == *"--editor"* && "$*" == *"--verbose"* ]]; then
	echo "Completed load for: 'res://addons/device_power/plugin.gd'"
fi
if [[ "$*" == *"--script res://tests/reload_native.gd"* ]]; then
	echo "reload check: editor open, reload and quit without a crash"
fi
SH
chmod +x "$fixture/bin/godot"

export PATH="$fixture/bin:$PATH"
export GODOT="$fixture/bin/godot"
export GODOT_CPP="$fixture/godot-cpp"
export MKTEMP_TMPDIR_LOG="$fixture/mktemp-tmpdir.log"
mkdir -p "$GODOT_CPP"
touch "$GODOT_CPP/SConstruct"

# The relative TMPDIR exists only under $fixture/caller, not under $fixture/repo.
cd "$fixture/caller"
expected_tmpdir="$PWD/rel tmp"

check_script() {
	local label="$1"
	shift
	: >"$MKTEMP_TMPDIR_LOG"
	if ! out="$(TMPDIR="rel tmp" bash "$fixture/repo/scripts/$@" 2>&1)"; then
		echo "FAIL: $label failed with relative TMPDIR: $out" >&2
		exit 1
	fi
	if [[ ! -s "$MKTEMP_TMPDIR_LOG" ]]; then
		echo "FAIL: $label did not invoke mktemp" >&2
		exit 1
	fi
	while IFS= read -r seen; do
		if [[ "$seen" != "$expected_tmpdir" ]]; then
			echo "FAIL: $label called mktemp with TMPDIR='$seen', expected '$expected_tmpdir'" >&2
			exit 1
		fi
	done <"$MKTEMP_TMPDIR_LOG"
}

check_script "build_native.sh" build_native.sh
check_script "smoke_native.sh" smoke_native.sh
check_script "check_gdextension_reload.sh" check_gdextension_reload.sh
check_script "check.sh editor" check.sh editor

# package.sh must preserve Windows drive-letter TMPDIR values without prefixing PWD.
mkdir -p "$fixture/repo/addons/device_power/bin/debug" \
	"$fixture/repo/addons/device_power/bin/release" \
	"$fixture/real-tmp"
cp "$repo_root/scripts/package.sh" "$fixture/repo/scripts/package.sh"
chmod +x "$fixture/repo/scripts/package.sh"
printf 'version="1.2.3"\n' >"$fixture/repo/addons/device_power/plugin.cfg"
touch "$fixture/repo/README.md" "$fixture/repo/LICENSE" "$fixture/repo/CHANGELOG.md" \
	"$fixture/repo/addons/device_power/icon.png" \
	"$fixture/repo/addons/device_power/LICENSE" \
	"$fixture/repo/addons/device_power/device_power.gd" \
	"$fixture/repo/addons/device_power/export_plugin.gd" \
	"$fixture/repo/addons/device_power/bin/debug/device_power-debug.aar" \
	"$fixture/repo/addons/device_power/bin/release/device_power-release.aar"

mkdir -p "$fixture/win-bin"
cat >"$fixture/win-bin/mktemp" <<SH
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "\${TMPDIR:-}" >>"\$MKTEMP_TMPDIR_LOG"
TMPDIR="$fixture/real-tmp" exec "$real_mktemp" "\$@"
SH
chmod +x "$fixture/win-bin/mktemp"

for win_tmp in 'C:/rel tmp' 'C:\rel tmp'; do
	: >"$MKTEMP_TMPDIR_LOG"
	if ! out="$(
		PATH="$fixture/win-bin:$PATH" \
			TMPDIR="$win_tmp" \
			SOURCE_DATE_EPOCH=1700000000 \
			bash "$fixture/repo/scripts/package.sh" 1.2.3 2>&1
	)"; then
		echo "FAIL: package.sh failed with TMPDIR='$win_tmp': $out" >&2
		exit 1
	fi
	if [[ ! -s "$MKTEMP_TMPDIR_LOG" ]]; then
		echo "FAIL: package.sh did not invoke mktemp for TMPDIR='$win_tmp'" >&2
		exit 1
	fi
	while IFS= read -r seen; do
		if [[ "$seen" != "$win_tmp" ]]; then
			echo "FAIL: package.sh called mktemp with TMPDIR='$seen', expected '$win_tmp'" >&2
			exit 1
		fi
	done <"$MKTEMP_TMPDIR_LOG"
done

echo "scripts relative TMPDIR anchoring ok"
