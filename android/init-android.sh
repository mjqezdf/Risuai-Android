#!/usr/bin/env bash
# Post-processes a freshly generated src-tauri/gen/android project.
#
# Why this exists: `tauri android init` scaffolds gen/android from the local
# machine (including absolute paths into the Cargo registry), so the directory
# is git-ignored and every contributor generates their own copy. The scaffold's
# release build type is not meant for distribution, so this script applies the
# port-specific tweaks. It is idempotent: re-run it after every `init`.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"
gradle_file="$root/src-tauri/gen/android/app/build.gradle.kts"

if [[ ! -f "$gradle_file" ]]; then
    echo "error: $gradle_file not found." >&2
    echo "run 'pnpm tauri android init' first, then re-run this script." >&2
    exit 1
fi

PY="${PYTHON:-}"
if [[ -z "$PY" ]]; then
    if command -v python3 >/dev/null 2>&1; then PY=python3
    elif command -v python >/dev/null 2>&1; then PY=python
    else echo "error: python 3 is required to patch the Gradle file" >&2; exit 1
    fi
fi

"$PY" - "$gradle_file" <<'PYEOF'
import re
import sys

path = sys.argv[1]
src = open(path, encoding="utf-8").read()
orig = src

# Drop the debug-only override from the release build type (debug build keeps
# its own isDebuggable). Matches the getByName("release") block only.
def strip_release_debug(m):
    body = m.group(0)
    body = re.sub(r"[ \t]*//[^\n]*debuggable[^\n]*\n", "", body, flags=re.I)
    body = re.sub(r"[ \t]*isDebuggable\s*=\s*true[^\n]*\n", "", body)
    return body

src = re.sub(r'getByName\("release"\)\s*\{[^}]*\}', strip_release_debug, src, count=1)

if src != orig:
    open(path, "w", encoding="utf-8", newline="").write(src)
    print("patched: removed isDebuggable=true from the release build type")
else:
    print("already patched (nothing to do)")
PYEOF

echo
echo "Next steps: see android/README.md, section 'Build (per ABI)'."
