#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
#
# Regression check: scripts/install_godot.sh must require exactly two fields
# and a 128-hex digest on matching SHA512-SUMS.txt lines.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "${fixture:-}"' EXIT

mkdir -p "$fixture/bin"
python3 - "$fixture" <<'PY'
import hashlib
import sys
import zipfile
from pathlib import Path

root = Path(sys.argv[1])
archive = "Godot_v4.8-stable_linux.x86_64"
zip_path = root / f"{archive}.zip"
with zipfile.ZipFile(zip_path, "w") as zf:
    zf.writestr(archive, "#!/bin/sh\necho fake-godot\n")
digest = hashlib.sha512(zip_path.read_bytes()).hexdigest()
(root / "valid.txt").write_text(f"{digest} *{archive}.zip\r\n", encoding="ascii")
(root / "trailing.txt").write_text(f"{digest}  {archive}.zip extra\n", encoding="ascii")
(root / "malformed-first.txt").write_text(
    f"not-a-digest  {archive}.zip\n{digest}  {archive}.zip\n", encoding="ascii"
)
PY

cat >"$fixture/bin/curl" <<EOF
#!/usr/bin/env bash
set -euo pipefail
out=""
url=""
while [[ \$# -gt 0 ]]; do
	case "\$1" in
		--output | -o) out="\$2"; shift 2 ;;
		*) url="\$1"; shift ;;
	esac
done
case "\$url" in
	*SHA512-SUMS.txt) cp "\$TEST_SUMS" "\$out" ;;
	*Godot_v4.8-stable_linux.x86_64.zip) cp "$fixture/Godot_v4.8-stable_linux.x86_64.zip" "\$out" ;;
	*) echo "unexpected curl url: \$url" >&2; exit 22 ;;
esac
EOF
chmod +x "$fixture/bin/curl"

# 1. Valid binary-mode CRLF line succeeds.
dest="$fixture/godot-valid"
TEST_SUMS="$fixture/valid.txt" PATH="$fixture/bin:$PATH" \
	bash "$repo_root/scripts/install_godot.sh" 4.8 "$dest" x86_64 >/dev/null
if [[ ! -x "$dest" ]]; then
	echo "install_godot.sh did not accept valid binary-mode CRLF checksum" >&2
	exit 1
fi

# 2. Trailing token on checksum line must be rejected.
dest="$fixture/godot-trailing"
if TEST_SUMS="$fixture/trailing.txt" PATH="$fixture/bin:$PATH" \
	bash "$repo_root/scripts/install_godot.sh" 4.8 "$dest" x86_64 >/dev/null 2>&1; then
	echo "install_godot.sh unexpectedly accepted checksum line with trailing token" >&2
	exit 1
fi

# 3. A malformed earlier line must not shadow a valid matching entry.
dest="$fixture/godot-malformed-first"
TEST_SUMS="$fixture/malformed-first.txt" PATH="$fixture/bin:$PATH" \
	bash "$repo_root/scripts/install_godot.sh" 4.8 "$dest" x86_64 >/dev/null
if [[ ! -x "$dest" ]]; then
	echo "install_godot.sh failed to skip malformed earlier checksum line" >&2
	exit 1
fi

echo "install_godot checksum field validation ok"
