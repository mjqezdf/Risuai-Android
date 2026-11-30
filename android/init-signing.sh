#!/usr/bin/env bash
# Configures the generated Android project (src-tauri/gen/android) to sign the
# release build with your own keystore.
#
# The output is written into gen/android, which is git-ignored, so no keystore
# or password ever reaches the repository. Never copy these values elsewhere.
#
# Usage:
#   android/init-signing.sh \
#     --store-file /path/to/risuai-release.jks \
#     --key-alias risuai \
#     --store-password '...' --key-password '...'
#
# Or export RISU_STORE_FILE / RISU_STORE_PASSWORD / RISU_KEY_ALIAS /
# RISU_KEY_PASSWORD (for example from the repo's ignored .env.local) and run
# without arguments. Re-running is safe: previous values are replaced.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"
gen="$root/src-tauri/gen/android"
app_gradle="$gen/app/build.gradle.kts"
gradle_props="$gen/gradle.properties"

STORE_FILE="${RISU_STORE_FILE:-}"
STORE_PASSWORD="${RISU_STORE_PASSWORD:-}"
KEY_ALIAS="${RISU_KEY_ALIAS:-}"
KEY_PASSWORD="${RISU_KEY_PASSWORD:-}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --store-file)     STORE_FILE="$2"; shift 2 ;;
        --key-alias)      KEY_ALIAS="$2"; shift 2 ;;
        --store-password) STORE_PASSWORD="$2"; shift 2 ;;
        --key-password)   KEY_PASSWORD="$2"; shift 2 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

# Fall back to RISU_* keys in ignored .env.local files. Both the repo and its
# parent directory are checked (the parent holds this port's local env), and a
# missing variable is filled from either.
for ENV_LOCAL in "$root/.env.local" "$(cd "$root/.." && pwd)/.env.local"; do
    [[ -n "$STORE_FILE" && -n "$KEY_ALIAS" && -n "$STORE_PASSWORD" && -n "$KEY_PASSWORD" ]] && break
    [[ -f "$ENV_LOCAL" ]] || continue
    grep -q '^RISU_' "$ENV_LOCAL" || continue
    echo "reading signing settings from $ENV_LOCAL"
    while IFS='=' read -r k v; do
        v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"
        case "$k" in
            RISU_STORE_FILE)     [[ -z "$STORE_FILE" ]]     && STORE_FILE="$v" ;;
            RISU_STORE_PASSWORD) [[ -z "$STORE_PASSWORD" ]] && STORE_PASSWORD="$v" ;;
            RISU_KEY_ALIAS)      [[ -z "$KEY_ALIAS" ]]      && KEY_ALIAS="$v" ;;
            RISU_KEY_PASSWORD)   [[ -z "$KEY_PASSWORD" ]]   && KEY_PASSWORD="$v" ;;
        esac
    done < <(grep -E '^RISU_(STORE_FILE|STORE_PASSWORD|KEY_ALIAS|KEY_PASSWORD)=' "$ENV_LOCAL" || true)
done

missing=()
[[ -n "$STORE_FILE" ]]     || missing+=(--store-file)
[[ -n "$KEY_ALIAS" ]]      || missing+=(--key-alias)
[[ -n "$STORE_PASSWORD" ]] || missing+=(--store-password)
[[ -n "$KEY_PASSWORD" ]]   || missing+=(--key-password)
if [[ ${#missing[@]} -gt 0 ]]; then
    echo "error: missing signing settings: ${missing[*]}" >&2
    echo "pass them as flags or via RISU_* environment variables." >&2
    exit 1
fi
if [[ ! -f "$STORE_FILE" ]]; then
    echo "error: keystore not found: $STORE_FILE" >&2
    exit 1
fi
if [[ ! -f "$app_gradle" ]]; then
    echo "error: $app_gradle not found." >&2
    echo "run 'pnpm tauri android init', then android/init-android.sh, then this." >&2
    exit 1
fi

# Replace any previous block so the script is idempotent.
python - "$gradle_props" "$STORE_FILE" "$STORE_PASSWORD" "$KEY_ALIAS" "$KEY_PASSWORD" <<'PYEOF'
import re, sys
path, store_file, store_pw, alias, key_pw = sys.argv[1:6]
try:
    src = open(path, encoding="utf-8").read()
except FileNotFoundError:
    src = ""
src = re.sub(r"\n*#\s*-+\s*risu signing.*?(?=\n#\s*-|\Z)", "", src, flags=re.S)
block = (
    "\n# ---------------- risu signing (local only; gen/ is git-ignored) ----------------\n"
    f"RISU_STORE_FILE={store_file}\n"
    f"RISU_STORE_PASSWORD={store_pw}\n"
    f"RISU_KEY_ALIAS={alias}\n"
    f"RISU_KEY_PASSWORD={key_pw}\n"
)
open(path, "w", encoding="utf-8", newline="").write(src.rstrip("\n") + "\n" + block)
print(f"wrote signing properties to {path}")
PYEOF

python - "$app_gradle" <<'PYEOF'
import re, sys
path = sys.argv[1]
src = open(path, encoding="utf-8").read()
orig = src

signing_block = '''    signingConfigs {
        create("release") {
            storeFile = file(properties["RISU_STORE_FILE"] ?: "release.jks")
            storePassword = (properties["RISU_STORE_PASSWORD"] ?: "") as String
            keyAlias = (properties["RISU_KEY_ALIAS"] ?: "") as String
            keyPassword = (properties["RISU_KEY_PASSWORD"] ?: "") as String
        }
    }

'''

if 'signingConfigs {' not in src:
    new = re.sub(r'(\nandroid\s*\{)', r'\1\n' + signing_block, src, count=1)
    if new == src:
        raise SystemExit("error: could not locate the android { block")
    src = new

if 'signingConfig = signingConfigs' not in src:
    new = re.sub(
        r'(getByName\("release"\)\s*\{)',
        r'\1\n            signingConfig = signingConfigs.getByName("release")',
        src, count=1)
    if new == src:
        raise SystemExit("error: could not locate the release build type")
    src = new

if src != orig:
    open(path, "w", encoding="utf-8", newline="").write(src)
    print("patched: release build now signs with the RISU_* keystore")
else:
    print("already patched (nothing to do)")
PYEOF

echo
echo "Back up '$STORE_FILE' — losing it means you can no longer update the app."
echo "Build with: ./gradlew :app:assembleArm64Release -x rustBuildArm64Release"
