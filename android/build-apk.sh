#!/usr/bin/env bash
# Builds the RisuAI Android APK (frontend + Rust + Gradle) in one command.
#
# Portable counterpart of android/build-apk.ps1. Needs on PATH:
#
#   * Node.js >= 22.13 and pnpm (or corepack)
#   * a JDK 17
#   * the Android SDK   (ANDROID_HOME / ANDROID_SDK_ROOT)
#   * the Android NDK r27 (ANDROID_NDK_HOME / NDK_HOME, or $ANDROID_HOME/ndk/r27*)
#   * a Rust toolchain with the Android target installed
#
# Before the first run, generate the (git-ignored) Gradle project:
#
#   pnpm tauri android init
#   bash android/init-android.sh
#
# Usage:
#   bash android/build-apk.sh                 # arm64 release APK
#   bash android/build-apk.sh --abi x86_64     # emulator build
#   bash android/build-apk.sh --skip-frontend
#   bash android/build-apk.sh --skip-rust
#   bash android/build-apk.sh --devtools      # DIAGNOSTIC build only, never distribute
set -euo pipefail

ABI='arm64'
SKIP_FRONTEND=0
SKIP_RUST=0
DEVTOOLS=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --abi)            ABI="$2"; shift 2 ;;
        --skip-frontend)  SKIP_FRONTEND=1; shift ;;
        --skip-rust)      SKIP_RUST=1; shift ;;
        --devtools)       DEVTOOLS=1; shift ;;
        -h|--help)        sed -n '2,25p' "$0"; exit 0 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"
gen="$root/src-tauri/gen/android"

step()  { printf '\n==> %s\n' "$1"; }
ok()    { printf '    %s\n' "$1"; }
note()  { printf '    %s\n' "$1"; }
warn2() { printf '    %s\n' "$1"; }

[[ -f "$root/src-tauri/Cargo.toml" ]] || { echo "error: $root is not the RisuAI repository." >&2; exit 1; }
[[ -d "$gen" ]] || {
    echo "error: $gen does not exist." >&2
    echo "run 'pnpm tauri android init' and then 'bash android/init-android.sh' first." >&2
    exit 1
}

# ---------------------------------------------------------------- toolchain
command -v node >/dev/null 2>&1 || { echo "error: node was not found on PATH." >&2; exit 1; }
if command -v pnpm >/dev/null 2>&1; then
    PNPM=(pnpm)
elif command -v corepack >/dev/null 2>&1; then
    PNPM=(corepack pnpm)
else
    echo "error: neither pnpm nor corepack was found on PATH." >&2; exit 1
fi

sdk_dir="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [[ -z "$sdk_dir" ]]; then
    echo "error: set ANDROID_HOME (or ANDROID_SDK_ROOT)." >&2; exit 1
fi

ndk_dir="${ANDROID_NDK_HOME:-${NDK_HOME:-}}"
if [[ -z "$ndk_dir" && -d "$sdk_dir/ndk" ]]; then
    # Prefer r27, the version this port was developed against.
    ndk_dir="$(find "$sdk_dir/ndk" -maxdepth 1 -mindepth 1 -type d -name '27.*' 2>/dev/null | sort -r | head -1)"
    [[ -z "$ndk_dir" ]] && ndk_dir="$(find "$sdk_dir/ndk" -maxdepth 1 -mindepth 1 -type d 2>/dev/null | sort -r | head -1)"
fi
[[ -n "$ndk_dir" && -d "$ndk_dir" ]] || { echo "error: the Android NDK was not found. Set ANDROID_NDK_HOME." >&2; exit 1; }

host_tag='linux-x86_64'
[[ "$(uname -s)" == 'Darwin' ]] && host_tag='darwin-x86_64'
ndk_bin="$ndk_dir/toolchains/llvm/prebuilt/$host_tag/bin"
[[ -d "$ndk_bin" ]] || { echo "error: the NDK clang wrappers were not found under $ndk_dir." >&2; exit 1; }

command -v java >/dev/null 2>&1 || { echo "error: java was not found on PATH (JDK 17 required)." >&2; exit 1; }

step "Repository: $root"
note "node      : $(node --version)"
note "sdk       : $sdk_dir"
note "ndk       : $ndk_dir"
note "java      : $(java -version 2>&1 | head -1)"

# ---------------------------------------------------------------- frontend
if [[ $SKIP_FRONTEND -eq 0 ]]; then
    step 'Building the frontend (vite build, no source maps)'
    # `tauribuild` is a plain `vite build`. `build` adds --sourcemap, which
    # would embed ~85 MB of .js.map files into the .so and leak the sources
    # into the APK. Never use `pnpm run build` for an APK.
    (cd "$root" && "${PNPM[@]}" run tauribuild)
else
    step 'Skipping the frontend'
    note 'using the existing dist/'
fi

# -------------------------------------------------------------------- rust
case "$ABI" in
    arm64)   triple='aarch64-linux-android'; jni='arm64-v8a'; gradle_task='assembleArm64Release';   rust_task='rustBuildArm64Release' ;;
    x86_64)  triple='x86_64-linux-android';  jni='x86_64';     gradle_task='assembleX86_64Release';  rust_task='rustBuildX86_64Release' ;;
    *) echo "error: unknown --abi '$ABI' (expected arm64 or x86_64)." >&2; exit 2 ;;
esac

if [[ $SKIP_RUST -eq 0 ]]; then
    step "Cross-compiling the Rust library ($triple)"
    api=24
    env_name="${triple//-/_}"
    up="${env_name^^}"
    export "CC_${env_name}=$ndk_bin/${triple}${api}-clang"
    export "CXX_${env_name}=$ndk_bin/${triple}${api}-clang++"
    export "AR_${env_name}=$ndk_bin/llvm-ar"
    export "CARGO_TARGET_${up}_LINKER=$ndk_bin/${triple}${api}-clang"

    features='tauri/custom-protocol'
    if [[ $DEVTOOLS -eq 1 ]]; then
        features="$features,devtools"
        warn2 'devtools is ENABLED - this is a diagnostic build, do NOT distribute it.'
    fi

    (cd "$root/src-tauri" && cargo build --target "$triple" --features "$features" --lib --release)

    so="$root/src-tauri/target/$triple/release/librisuai_lib.so"
    [[ -f "$so" ]] || { echo "error: $so was not produced." >&2; exit 1; }
    dest="$gen/app/src/main/jniLibs/$jni"
    mkdir -p "$dest"
    cp "$so" "$dest/librisuai_lib.so"
    ok "staged librisuai_lib.so -> $dest"
    note "$(du -h "$so" | cut -f1)"
else
    step 'Skipping the Rust build'
fi

# ------------------------------------------------------------ version sync
# `gen/android/app/tauri.properties` is a one-off snapshot written by
# `tauri android init`. This packaging path bypasses the Tauri CLI, so without
# this step a bumped tauri.conf.json version would not change the APK's
# versionName / versionCode.
conf_version="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$root/src-tauri/tauri.conf.json" | head -1)"
[[ -n "$conf_version" ]] || { echo "error: could not read the version from tauri.conf.json." >&2; exit 1; }
IFS='.' read -r v_major v_minor v_patch <<< "$conf_version"
[[ -n "${v_patch:-}" ]] || { echo "error: the version is not x.y.z: $conf_version" >&2; exit 1; }
ver_code=$(( v_major * 1000000 + v_minor * 1000 + v_patch ))
[[ $ver_code -le 2147483647 ]] || { echo "error: the derived versionCode $ver_code exceeds the Int32 limit." >&2; exit 1; }

props_path="$gen/app/tauri.properties"
props_body="tauri.android.versionName=$conf_version
tauri.android.versionCode=$ver_code
"
if [[ ! -f "$props_path" ]] || [[ "$(cat "$props_path")" != "$props_body" ]]; then
    printf '%s' "$props_body" > "$props_path"
    ok "version synced: $conf_version ($ver_code)"
else
    note "version already $conf_version ($ver_code)"
fi

# ------------------------------------------------------------------ gradle
step "Gradle ($gradle_task)"
(cd "$gen" && ./gradlew "$gradle_task" -x "$rust_task" --console=plain)

apk="$(find "$gen/app/build/outputs" -name '*.apk' -type f 2>/dev/null | xargs -r ls -t 2>/dev/null | head -1)"
[[ -n "$apk" ]] || { echo 'error: no APK was produced.' >&2; exit 1; }
ok "APK: $apk ($(du -h "$apk" | cut -f1))"
note "sha256: $(sha256sum "$apk" | cut -d' ' -f1)"

[[ $DEVTOOLS -eq 1 ]] && warn2 'This APK has WebView remote debugging enabled. Do NOT distribute it.'
exit 0
