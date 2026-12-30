#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
#
# Regression check: scripts/install_godot.sh must ignore inherited Info-ZIP
# defaults (UNZIP, UNZIPOPT) when extracting the verified Godot archive.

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
(root / "SHA512-SUMS.txt").write_text(f"{digest}  {archive}.zip\n", encoding="ascii")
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
	*SHA512-SUMS.txt) cp "$fixture/SHA512-SUMS.txt" "\$out" ;;
	*Godot_v4.8-stable_linux.x86_64.zip) cp "$fixture/Godot_v4.8-stable_linux.x86_64.zip" "\$out" ;;
	*) echo "unexpected curl url: \$url" >&2; exit 22 ;;
esac
EOF
chmod +x "$fixture/bin/curl"

for pair in UNZIP=-Z UNZIPOPT=-l; do
	dest="$fixture/godot-${pair%%=*}"
	PATH="$fixture/bin:$PATH" env "$pair" \
		bash "$repo_root/scripts/install_godot.sh" 4.8 "$dest" x86_64 >/dev/null
	if [[ ! -x "$dest" ]]; then
		echo "install_godot.sh did not install executable when ${pair%%=*} was set" >&2
		exit 1
	fi
done

echo "install_godot Info-ZIP env isolation ok"
