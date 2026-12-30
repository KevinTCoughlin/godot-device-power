#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
#
# Opens the editor headlessly with the installed GDExtension, reloads that
# extension, and quits. A crash or a non-zero exit fails the check.
#
# This is the Linux trial for Godot 4.9's early-init fix
# (godotengine/godot#125122 / godotengine/godot-cpp#2084). Run after
# scripts/build_native.sh. The installed .gdextension is marked reloadable
# for this check only; scripts/build_native.sh is left unchanged.

set -euo pipefail
# Ignore an inherited CDPATH when resolving the repository root.
unset CDPATH

# Keep relative temporary paths anchored to the caller across directory changes.
if [[ -n "${TMPDIR:-}" && "${TMPDIR}" != /* && ! "${TMPDIR}" =~ ^[A-Za-z]:[\\/] ]]; then
	export TMPDIR="${PWD}/${TMPDIR}"
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

GODOT_BIN="${GODOT:-}"
if [[ -z "${GODOT_BIN}" ]]; then
	for candidate in godot godot4 Godot; do
		if command -v "${candidate}" >/dev/null 2>&1; then
			GODOT_BIN="${candidate}"
			break
		fi
	done
fi
if [[ -z "${GODOT_BIN}" ]]; then
	echo "No Godot binary found. Set GODOT=/path/to/godot (4.7 or newer)." >&2
	exit 2
fi

gdextension="${REPO_ROOT}/addons/device_power/bin/native/device_power_native.gdextension"
if [[ ! -f "${gdextension}" ]]; then
	echo "No installed GDExtension at ${gdextension}. Run scripts/build_native.sh first." >&2
	exit 1
fi

# Hot reload is opt-in on the .gdextension. The shipped file stays as
# scripts/build_native.sh wrote it; this trial copy is gitignored.
if ! grep -qE '^reloadable[[:space:]]*=' "${gdextension}"; then
	# Insert under [configuration], before the blank line that precedes [libraries].
	tmp="$(mktemp)"
	trap 'rm -f "${tmp:-}"' EXIT
	awk '
		BEGIN { inserted = 0 }
		{
			print
			if (!inserted && $0 ~ /^compatibility_minimum[[:space:]]*=/) {
				print "reloadable = true"
				inserted = 1
			}
		}
		END {
			if (!inserted) {
				exit 1
			}
		}
	' "${gdextension}" >"${tmp}"
	mv "${tmp}" "${gdextension}"
	trap - EXIT
fi

echo "Using Godot: $("${GODOT_BIN}" --headless --version)"
echo "GDExtension:"
cat "${gdextension}"

# The global class cache and the extension list are written by an import.
# A fresh tree has neither. Godot 4.7 can crash while quitting after the
# first import; retry once.
if ! "${GODOT_BIN}" --headless --path "${REPO_ROOT}" --import >/dev/null 2>&1; then
	echo "warning: the first import failed (known Godot 4.7 crash on quit); retrying once" >&2
	"${GODOT_BIN}" --headless --path "${REPO_ROOT}" --import >/dev/null
fi

log="$(mktemp)"
trap 'rm -f "${log:-}"' EXIT
set +e
# --quit-after ends the editor after the reload script has finished. The
# crash this check is looking for (godot-cpp#2084) is a non-zero exit at
# quit, not a clean shutdown.
"${GODOT_BIN}" --headless --editor --path "${REPO_ROOT}" --quit-after 180 \
	--script res://tests/reload_native.gd >"${log}" 2>&1
status=$?
set -e
cat "${log}"
if [[ "${status}" -ne 0 ]]; then
	echo "GDExtension reload check exited ${status}" >&2
	exit "${status}"
fi
# Headless --editor --script on 4.9-dev1 logs RID leak errors at exit even
# after a successful reload. Those are not the early-init crash. Any other
# ERROR or SCRIPT ERROR still fails the check.
if grep -E "^(SCRIPT )?ERROR|Parse Error" "${log}" | grep -vE "RID allocations of type .+ leaked at exit"; then
	echo "GDExtension reload check logged an error" >&2
	exit 1
fi
if ! grep -q "reload check: editor open, reload and quit without a crash" "${log}"; then
	echo "GDExtension reload check did not finish the open/reload/quit sequence" >&2
	exit 1
fi
