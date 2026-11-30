# Building the Android APK

This fork ships the Tauri 2 Android port of RisuAI. The Android Gradle project
lives in `src-tauri/gen/android`, which is **not** committed: `tauri android
init` writes machine-specific paths into it (for example
`tauri.settings.gradle` points `:tauri-android` at the local Cargo registry),
so every contributor generates their own copy.

Everything outside `gen/` — the Rust entry point, the capability list, and the
frontend patches — is committed and cross-platform.

## Prerequisites

| Tool | Version / notes |
|---|---|
| Node.js | `>=22.13.0` (see `package.json` engines) |
| pnpm | `11.28.10` (`corepack enable` or `npm i -g pnpm@11.28.10`) |
| Rust | stable, plus `aarch64-linux-android` and/or `x86_64-linux-android` targets (`rustup target add ...`) |
| Android SDK | Platform 34, Build-Tools 34.x, set `ANDROID_HOME` |
| Android NDK | r27 (27.0.12077973), set `ANDROID_NDK_HOME` / `NDK_HOME` |
| JDK | 17 |

## One-time project generation

```bash
pnpm install
pnpm tauri android init          # creates src-tauri/gen/android
```

After `init`, drop the temporary debug flag from the release build type so the
shipped APK is not debuggable:

```bash
bash android/init-android.sh     # idempotent: re-run after a fresh init
```

The script only rewrites `gen/android/app/build.gradle.kts`; it never touches
your Cargo or frontend sources.

## Build (per ABI)

Run from the repository root. `<triple>` is `aarch64_linux_android` for
`arm64-v8a`, or `x86_64_linux_android` for `x86_64`.

### 1. Frontend

```bash
npx vite build                  # no source maps; matches what the APK embeds
```

If you rebuild the frontend, the Rust crate must be rebuilt too — see
`src-tauri/build.rs`, which registers `../dist` as a cargo rerun trigger because
`tauri-build` does not track `frontendDist` on its own.

### 2. Rust static library

Point Cargo at the NDK toolchain. On Windows (Git Bash) the linker wrappers are
`.cmd` files:

```bash
export ANDROID_NDK_HOME="$HOME/AppData/Local/Android/Sdk/ndk/27.0.12077973"
NB="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/windows-x86_64/bin"
TRIPLE=aarch64_linux_android
UP=$(echo "$TRIPLE" | tr '[:lower:]' '[:upper:]' | tr '-' '_')
export "CC_$TRIPLE=$NB/aarch64-linux-android24-clang.cmd" \
       "CXX_$TRIPLE=$NB/aarch64-linux-android24-clang++.cmd" \
       "AR_$TRIPLE=$NB/llvm-ar.exe" \
       "CARGO_TARGET_${UP}_LINKER=$NB/aarch64-linux-android24-clang.cmd"

cd src-tauri
cargo build --target "$TRIPLE" --features tauri/custom-protocol --lib --release
```

On macOS/Linux the same variables point at the extension-less
`.../clang`, `.../clang++`, `.../llvm-ar` binaries.

Missing these variables makes Cargo silently fall back to the host MinGW/GNU
linker and fail with confusing errors.

### 3. Stage the `.so`

```bash
mkdir -p src-tauri/gen/android/app/src/main/jniLibs/arm64-v8a
cp src-tauri/target/aarch64-linux-android/release/librisuai_lib.so \
   src-tauri/gen/android/app/src/main/jniLibs/arm64-v8a/
```

Keep the staged filename equal to `lib` + `[lib] name` + `.so` in `Cargo.toml`
(the Android Kotlin side calls `System.loadLibrary("<name>")`, and the Rust
Gradle task regenerates that call from the manifest). A mismatched name still
packages, but fails at launch with `dlopen failed: library "lib<name>.so" not
found` — check the name character by character; `risuai`/`risurai` differ by
one `r` and are easy to misread.

The Tauri assets directory (`src-tauri/gen/android/app/src/main/assets`) can
stay empty: the frontend `dist/` is embedded inside the `.so` by
`tauri-build`.

### 4. Gradle

```bash
cd src-tauri/gen/android
rm -rf app/build/outputs      # avoids incremental zip padding inflating the APK
JAVA_HOME=/path/to/jdk-17 \
ANDROID_HOME="$HOME/App/Sdk" \
./gradlew :app:assembleArm64Release -x rustBuildArm64Release
```

Use `assembleX86_64Release` / `-x rustBuildX86_64Release` for the emulator
build.

### 5. Sign

Generate a release keystore once, then bind it to the generated project. The
keystore and passwords are written into the git-ignored
`gen/android/gradle.properties`, never into the repository.

```bash
keytool -genkeypair -keystore /path/to/risuai-release.jks -alias risuai \
  -keyalg RSA -keysize 4096 -validity 36500 \
  -storepass '...' -keypass '...' -dname "CN=RisuAI, OU=Mobile, O=RisuAI, C=US"

android/init-signing.sh \
  --store-file /path/to/risuai-release.jks --key-alias risuai \
  --store-password '...' --key-password '...'
# or: export RISU_STORE_FILE/RISU_KEY_ALIAS/RISU_STORE_PASSWORD/RISU_KEY_PASSWORD
```

`init-signing.sh` adds a `signingConfigs.release` block and binds it to the
release build type. Use forward slashes in `--store-file` (Java properties treat
`\` as an escape). Back up the `.jks`: losing it means you can no longer ship
updates to existing installs. Alternatively leave the debug-keyed build and
re-sign the APK afterwards with
[uber-apk-signer](https://github.com/patrickfav/uber-apk-signer).

## Legal documents before distributing

Upstream requires forks that distribute builds to carry their own Terms of
Service and Privacy Policy (see `src/lib/Others/Legal.svelte`). Host the pages
yourself, point `VITE_RISU_TERMS_URL` / `VITE_RISU_PRIVACY_URL` (or
`src/ts/legal.ts`) at them, keep the ToS prompt in front of login/API usage,
and only then build with `VITE_RISU_LEGAL_CONFIGURED=TRUE`. Drafts to adapt are
in [`legal/terms.md`](../legal/terms.md) and [`legal/privacy.md`](../legal/privacy.md)
— they are starting points, not legal advice.

## Gotchas this port already solved

* **JS ↔ Rust plugin versions must match.** `@tauri-apps/plugin-http` and
  `tauri-plugin-http` changed their IPC protocol between releases; a mismatch
  fails client-side with `missing client-config header`. `Cargo.toml` and
  `package.json` are kept in sync and `src-tauri/Cargo.lock` is committed.
* **`tauri #14694` startup deadlock.** The main thread takes the plugin mutex
  during `onPageLoaded` while IPC threads hold it for plugin commands; on
  Android this deadlocks into a black-screen ANR. `lib.rs` signals page-load
  completion via `on_page_load` and `bootstrap.ts` defers the first plugin
  calls until that signal. Keep both halves when merging upstream.
* **transformers.js wasm backend.** ONNX Runtime Web defaults to
  `cdn.jsdelivr.net`, unreachable on some networks; `/onnx/*` is bundled from
  `public/onnx/` and selected with `env.backends.onnx.wasm.wasmPaths`.
* **Stale embedded frontend.** `tauri-build` does not rerun on `dist`
  changes; `src-tauri/build.rs` adds that trigger. Without it a manual `cargo
  build` silently embeds an old `dist/`.

## Keeping up with upstream

Pull from `https://github.com/kwaroran/Risuai.git` and re-check these touch
points before building: the deadlock workaround above, the plugin version
pairing, and `wasmPaths`. If upstream fixes tauri#14694 or unifies the plugin
protocol, the workarounds can be dropped.
