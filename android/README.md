# Building the Android APK

**English** · [简体中文](README.zh-CN.md)

This fork ships the Tauri 2 Android port of RisuAI.

The Android Gradle project lives in `src-tauri/gen/android`, which is **not**
committed: `tauri android init` writes machine-specific paths into it (for
example `tauri.settings.gradle` points `:tauri-android` at the local Cargo
registry, and `gradle.properties` holds your keystore passwords), so every
contributor generates their own copy.

Everything outside `gen/` — the Rust entry point, the capability list, and the
frontend patches — is committed and cross-platform.

- [Quick start](#quick-start)
- [Prerequisites](#prerequisites)
- [One-time project generation](#one-time-project-generation)
- [Signing](#signing)
- [What the build script does](#what-the-build-script-does)
- [Legal documents before distributing](#legal-documents-before-distributing)
- [Gotchas this port already solved](#gotchas-this-port-already-solved)
- [Known limitations](#known-limitations)

## Quick start

```bash
pnpm install
pnpm tauri android init          # scaffold src-tauri/gen/android
bash android/init-android.sh     # apply the port-specific Gradle tweaks
bash android/build-apk.sh        # frontend + Rust + Gradle -> the APK
```

On Windows, use the PowerShell script instead of the shell one:

```powershell
pnpm install
pnpm tauri android init
bash android/init-android.sh
.\android\build-apk.ps1
```

Both scripts print the APK's path, its size and its SHA-256 when they are
done.

| Flag (`.sh`) | Parameter (`.ps1`) | Effect |
|---|---|---|
| `--abi x86_64` | `-Abi x86_64` | build the emulator ABI instead of arm64 |
| `--skip-frontend` | `-SkipFrontend` | reuse the existing `dist/` |
| `--skip-rust` | `-SkipRust` | reuse the existing `librisuai_lib.so` |
| `--devtools` | `-Devtools` | **diagnostic build only** — turns on WebView remote debugging, never distribute it |

The script needs `node` and `pnpm` (or `corepack`) on `PATH`, a JDK 17, the
Android SDK (`ANDROID_HOME`), the NDK r27 (`ANDROID_NDK_HOME`) and a Rust
toolchain with the Android target installed
(`rustup target add aarch64-linux-android`).

## Prerequisites

| Tool | Version / notes |
|---|---|
| Node.js | `>=22.13.0` (see `package.json` engines) |
| pnpm | `11.28.10` (`corepack enable` or `npm i -g pnpm@11.28.10`) |
| Rust | stable, plus `aarch64-linux-android` and/or `x86_64-linux-android` targets (`rustup target add ...`) |
| Android SDK | Platform 34, Build-Tools 34.x, set `ANDROID_HOME` |
| Android NDK | r27 (27.0.12077973), set `ANDROID_NDK_HOME` / `NDK_HOME` |
| JDK | 17 |
| Python 3 | used by `init-android.sh` and `init-signing.sh` |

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

## Signing

Generate a release keystore once, then bind it to the generated project. The
keystore and the passwords are written into the git-ignored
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
release build type. Use forward slashes in `--store-file` (Java properties
treat `\` as an escape). Back up the `.jks`: losing it means you can no longer
ship updates to existing installs. Alternatively leave the debug-keyed build and
re-sign the APK afterwards with
[uber-apk-signer](https://github.com/patrickfav/uber-apk-signer).

## What the build script does

The pipeline is three stages:

```
dist/  ──vite build──►  src-tauri/build.rs registers ../dist as a cargo
                        rerun trigger, so a manual cargo build cannot embed
                        a stale dist
                            │
                            ▼
             cargo build --target aarch64-linux-android \
                  --features tauri/custom-protocol --lib --release
                            │
                            ▼  tauri-build embeds dist into the .so
              librisuai_lib.so  ──copy──►  gen/android/app/src/main/jniLibs/arm64-v8a/
                            │
                            ▼
                 gradlew :app:assembleArm64Release -x rustBuildArm64Release
                            │
                            ▼
                     app-arm64-release.apk
```

The Rust step's Gradle task is `rustBuildArm64Release`; because we compile the
library ourselves, Gradle has to be told to skip it (`-x rustBuildArm64Release`)
or it would run cargo a second time.

The script also rewrites `gen/android/app/tauri.properties` from the version in
`src-tauri/tauri.conf.json`, because that file is a one-off snapshot written by
`tauri android init` and this packaging path bypasses the Tauri CLI — without
it, a bumped version would not change the APK's `versionName` / `versionCode`.

### Doing it by hand

If you want to run the stages individually (or on a machine where the script's
toolchain discovery does not fit), here they are.

**1. Frontend**

```bash
npx vite build                  # no source maps; matches what the APK embeds
```

If you rebuild the frontend, the Rust crate must be rebuilt too — see
`src-tauri/build.rs`, which registers `../dist` as a cargo rerun trigger because
`tauri-build` does not track `frontendDist` on its own.

**2. Rust static library**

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

**3. Stage the `.so`**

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

**4. Gradle**

```bash
cd src-tauri/gen/android
rm -rf app/build/outputs      # avoids incremental zip padding inflating the APK
JAVA_HOME=/path/to/jdk-17 \
ANDROID_HOME="$HOME/App/Sdk" \
./gradlew :app:assembleArm64Release -x rustBuildArm64Release
```

Use `assembleX86_64Release` / `-x rustBuildX86_64Release` for the emulator
build.

## Legal documents before distributing

Upstream requires forks that distribute builds to carry their own Terms of
Service and Privacy Policy (see `src/lib/Others/Legal.svelte`). Host the pages
yourself, point `VITE_RISU_TERMS_URL` / `VITE_RISU_PRIVACY_URL` (or
`src/ts/legal.ts`) at them, keep the ToS prompt in front of login/API usage,
and only then build with `VITE_RISU_LEGAL_CONFIGURED=TRUE`. Drafts to adapt are
in [`docs/legal/terms.md`](../docs/legal/terms.md) and
[`docs/legal/privacy.md`](../docs/legal/privacy.md)
— they are starting points, not legal advice. The full checklist is in
[../docs/LEGAL.md](../docs/LEGAL.md).

**Do not set `VITE_RISU_LEGAL_CONFIGURED=TRUE` while the URLs still point at
upstream's pages.** That combination claims the build has its own legal
documents while linking to somebody else's.

## Gotchas this port already solved

* **A stalled request used to hang forever, silently.** Nothing bounded an API
  request: `globalFetch` only sets `requestTimeoutMs` for local-network routes,
  and `@tauri-apps/plugin-http` applies no timeout of its own, so a connection
  that is accepted but never answered (a dead local proxy, a black-holed VPN
  route) left the promise pending — the user saw "I sent a message and got no
  reply" with no error and no retry until the app was swiped away. Diagnosed
  from a device bugreport where the app's request reached the network
  (the API endpoint resolved, 443 connect issued) and then the uid produced
  no further network activity for 4.5 minutes while the process stayed alive.
  Two bounds now exist; keep both when merging upstream:
  `DEFAULT_API_REQUEST_TIMEOUT_MS` in `src/ts/globalApi.svelte.ts` (plus
  `connectTimeout` on the plugin request) and
  `STREAMED_FETCH_CONNECT_TIMEOUT_SECS` in `src-tauri/src/lib.rs` (the 600 s
  idle timeout only starts once bytes flow, so it never covered this case).
* **A timeout used to be retried, turning 3 minutes into 9.** The bound above
  makes the request fail, but `requestChatData` retries any plain failure up to
  `requestRetrys` times (default 2), and no provider could say *why* it failed —
  every one of them folds a failed fetch into `{ type: 'fail' }`. With a dead
  route that is 3 × 180 s before the user sees anything, which on a phone reads
  as "still no reply". `globalFetch` now counts local timeouts
  (`getTimedOutRequestCount`), and `requestChatData` marks the attempt `noRetry`
  when the counter moved during it, so it takes the existing fail-fast branch.
  The OpenAI chat-completions and Responses paths additionally return `noRetry`
  on `status === 408` with the message un-quoted, which also stops their
  tool-call follow-up loops. Measured on an emulator against a server that
  accepts and never answers: one connection, error after 180.03 s. A timeout no
  longer tries the fallback models either — that is deliberate: a second dead
  endpoint would only add another silent 3 minutes.
* **Release builds stopped exposing WebView remote debugging.** The `tauri`
  dependency used to enable its `devtools` feature unconditionally, which on
  Android calls `setWebContentsDebuggingEnabled` even in release: any computer
  with USB debugging authorised could attach over the Chrome DevTools protocol
  and read the app's data (localStorage, chat database, API keys). The feature
  is now opt-in (`devtools = ["tauri/devtools"]` in `src-tauri/Cargo.toml`) and
  the default build leaves it off. Build a local diagnostic APK with
  `android/build-apk.sh --devtools` (or
  `cargo build --features tauri/custom-protocol,devtools`) only when the CDP
  probes below are needed; never ship that APK. To confirm a build is clean,
  check that `setWebContentsDebuggingEnabled` is not among the strings of
  `lib/<abi>/librisuai_lib.so` inside the APK (it is present in a `--devtools`
  build, absent in the shipped one), or look for
  `webview_devtools_remote_<pid>` in `adb shell cat /proc/net/unix` on a **user
  build** device. Emulators and other `userdebug`/`eng` images enable WebView
  debugging for every app automatically (Chromium's `net-debugging.md`), so they
  cannot answer this question.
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
* **The local embedding model used to need a one-time download, and its failure looked
  like a chat bug.** Long-term memory (HypaMemory) defaults to `MiniLM`, an ONNX model
  that transformers.js fetches on first use: from
  `https://sv.risuai.xyz/transformers/<model>/` first, then from
  `https://huggingface.co` (unreachable from mainland China). Without the ~23 MB of
  weights a chat with memory on died during prompt building with a bare
  `TypeError: Failed to fetch` from `transformers.web-*.js` — the chat request was
  never sent — and the download showed no progress, so the first attempt looked like a
  freeze. The model now ships in `public/models/Xenova/all-MiniLM-L6-v2/` (Apache-2.0) and
  `initTransformers()` answers the mirror URLs from it, which counts as a cache hit so no
  download is attempted. It does run on Android: single-threaded wasm, because the WebView
  is not cross-origin isolated and has no `SharedArrayBuffer`. Only the q8 weights are
  bundled; other dtypes and models still download. The reproduction and the
  measurements are in [../docs/TROUBLESHOOTING.md](../docs/TROUBLESHOOTING.md) §3.4.
  Do not pick the `...GPU` embedding variants in a WebView: when `requestAdapter()`
  returns null, ONNX Runtime errors out instead of falling back to wasm.
* **Cloud embedding providers that run asymmetric models (NVIDIA NIM).** The
  "Custom (OpenAI-compatible)" embedding only sends `{ input, model }`. NVIDIA's free
  `nvidia/nemotron-3.5-embed-1b` / `-8b` answer `400 'input_type' parameter is required for
  asymmetric models`, while OpenAI itself rejects unknown request fields, so `input_type`
  cannot be added for everyone. `HypaProcesser.getEmbeds` now retries once with
  `input_type: 'query'` (similarity search) or `'passage'` (`embedDocuments`) when the server
  asks for it, and sends it straight away to that endpoint for the rest of the session.
  Verified against NVIDIA from the emulator build and against a local fake server that
  counts requests. The other embedding models NVIDIA still lists (`embed-qa-4`, `arctic-embed-l`, `nv-embedqa-mistral-7b-v2`, ...)
  return 404 "Not found for account". Stored memory vectors are not tagged with the model
  that produced them, so switching the embedding model means new chats or rebuilt memory.
* **Stale embedded frontend.** `tauri-build` does not rerun on `dist`
  changes; `src-tauri/build.rs` adds that trigger. Without it a manual `cargo
  build` silently embeds an old `dist/`.

### Verifying the timeouts without a device

Build for the emulator (`android/build-apk.sh --abi x86_64`, or
`./android/build-apk.ps1 -Abi x86_64`), install, and point a request at a
loopback TCP server that accepts connections and never writes anything back
(the emulator reaches the host at `10.0.2.2`). Expected: non-streaming fails
after ~180 s with `Request timed out after 180s …` and the server sees exactly
one connection; streaming fails after ~75 s with `No response from the server
after 75 seconds …`. Release builds ship without WebView remote debugging (see
the `devtools` gotcha below), so add `--devtools` to `android/build-apk.sh` (or
pass `--features tauri/custom-protocol,devtools` to cargo) when you need to
call the app's own `globalFetch` / `fetchNative` / `requestChatData` from the
devtools protocol instead of driving the UI. That diagnostic APK is for local
probing only. The full procedure is in
[../docs/RELEASE-CHECKLIST.md](../docs/RELEASE-CHECKLIST.md) §7.

## Known limitations

* **stdio MCP servers are disabled — and they were already disabled upstream.**
  The stdio transport is implemented on top of `tauri-plugin-shell`, which
  does not build for Android, and upstream's implementation sits behind an
  unconditional `throw new Error('stdio MCPs are temporally blocked')`, so it
  never ran there either. This fork removed the unreachable code below that
  `throw`. HTTP and SSE MCP servers are unaffected.
* **The desktop auto-updater points at upstream's release channel.** The
  endpoint and the public key in `src-tauri/tauri.conf.json` are upstream's and
  were left untouched, so a desktop build of this fork offers upstream's
  updates. Android does not auto-update at all.
* **The application id is still `co.aiclient.risu`.** Changing it would make
  the Android app a different app than the one users already have installed,
  so it cannot be upgraded in place.
* **Only arm64 and x86_64 are built.** There is no 32-bit ABI.
* **The `devtools` diagnostic build must never be distributed.** See
  [../SECURITY.md](../SECURITY.md).

## Keeping up with upstream

Pull from `https://github.com/kwaroran/Risuai.git` and re-check these touch
points before building: the deadlock workaround above, the plugin version
pairing, and `wasmPaths`. If upstream fixes tauri#14694 or unifies the plugin
protocol, the workarounds can be dropped. The complete divergence list, with
the reason for every change, is in
[../docs/UPSTREAM-SYNC.md](../docs/UPSTREAM-SYNC.md).
