#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
#
# Regression check: the macOS verification step in
# .github/workflows/native-macos.yml must capture tool output before calling
# grep -q under pipefail so large nm/otool listings cannot fail with SIGPIPE.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
workflow="$repo_root/.github/workflows/native-macos.yml"
fixture="$(mktemp -d)"
trap 'rm -rf "${fixture:-}"' EXIT

step_script="$fixture/verify.sh"
python3 - "$workflow" "$step_script" <<'PY'
import sys
from pathlib import Path

workflow = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
needle = "      - name: The library is universal and links only system frameworks"
start = workflow.index(needle) + 1
if workflow[start].strip() != "run: |":
    raise SystemExit(f"unexpected workflow format at line {start + 1}: {workflow[start]!r}")
script_lines = []
for line in workflow[start + 1 :]:
    if line and not line.startswith("          "):
        break
    script_lines.append(line[10:] if line.startswith("          ") else "")
Path(sys.argv[2]).write_text("\n".join(script_lines) + "\n", encoding="utf-8")
PY

mkdir -p "$fixture/bin" "$fixture/repo/addons/device_power/bin/native"
: >"$fixture/repo/addons/device_power/bin/native/device_power_native.gdextension"

cat >"$fixture/bin/lipo" <<'SH'
#!/usr/bin/env bash
printf 'Architectures in the fat file: %s are: x86_64 arm64\n' "$2"
SH

cat >"$fixture/bin/nm" <<'SH'
#!/usr/bin/env bash
if [[ "${FAKE_OMIT_INIT:-0}" != "1" ]]; then
	printf '0000000000001000 T _device_power_library_init\n'
fi
# Exceed a 64 KiB pipe buffer after the match so grep -q triggers SIGPIPE.
for ((i = 0; i < 2000; i++)); do
	printf '000000000000%04x T _godot_cpp_padding_symbol_name_%04d\n' "$i" "$i"
done
SH

cat >"$fixture/bin/otool" <<'SH'
#!/usr/bin/env bash
printf '%s:\n\t/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit\n' "$2"
for ((i = 0; i < 2000; i++)); do
	printf '\t/usr/lib/libpadding_framework_entry_%04d.dylib\n' "$i"
done
SH
chmod +x "$fixture/bin/lipo" "$fixture/bin/nm" "$fixture/bin/otool"

(
	cd "$fixture/repo"
	PATH="$fixture/bin:$PATH" bash "$step_script" >/dev/null
)

if (
	cd "$fixture/repo"
	FAKE_OMIT_INIT=1 PATH="$fixture/bin:$PATH" bash "$step_script" >/dev/null 2>&1
); then
	echo "Expected verification step to fail when _device_power_library_init is missing" >&2
	exit 1
fi

echo "native-macos workflow pipefail verification ok"
