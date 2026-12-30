#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
#
# Regression check: the Resolve version step in .github/workflows/release.yml
# must match plugin.cfg literally (grep -qxF), not as a regex where dots in
# the version match arbitrary characters.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
workflow="$repo_root/.github/workflows/release.yml"
fixture="$(mktemp -d)"
trap 'rm -rf "${fixture:-}"' EXIT

step_script="$fixture/resolve-version.sh"
python3 - "$workflow" "$step_script" <<'PY'
import sys
from pathlib import Path

workflow = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
needle = "      - name: Resolve version"
start = workflow.index(needle) + 1
while workflow[start].strip() != "run: |":
    start += 1
script_lines = []
for line in workflow[start + 1 :]:
    if line and not line.startswith("          "):
        break
    script_lines.append(line[10:] if line.startswith("          ") else "")
Path(sys.argv[2]).write_text("\n".join(script_lines) + "\n", encoding="utf-8")
PY

mkdir -p "$fixture/repo/addons/device_power"

run_case() {
	local cfg_version="$1" input_version="$2"
	printf 'version="%s"\n' "$cfg_version" >"$fixture/repo/addons/device_power/plugin.cfg"
	: >"$fixture/github_output"
	(
		cd "$fixture/repo"
		EVENT_NAME="workflow_dispatch" \
			INPUT_VERSION="$input_version" \
			REF_NAME="" \
			GITHUB_OUTPUT="$fixture/github_output" \
			bash "$step_script"
	)
}

# 1. Exact release and pre-release versions match.
run_case "1.2.3" "1.2.3"
grep -qxF "version=1.2.3" "$fixture/github_output"
run_case "1.2.3-rc.1" "1.2.3-rc.1"
grep -qxF "version=1.2.3-rc.1" "$fixture/github_output"

# 2. Dots in the version must not act as regex wildcards.
if run_case "1a2b3" "1.2.3" >/dev/null 2>&1; then
	echo "Expected Resolve version to reject plugin.cfg version 1a2b3 for input 1.2.3" >&2
	exit 1
fi
if run_case "1.2.3-rcX1" "1.2.3-rc.1" >/dev/null 2>&1; then
	echo "Expected Resolve version to reject plugin.cfg version 1.2.3-rcX1 for input 1.2.3-rc.1" >&2
	exit 1
fi

echo "release workflow fixed-string version check ok"
