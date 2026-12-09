# Release checklist

Run through this before you ship an APK. Every item is a command you can copy.

```bash
export JAVA_HOME=/path/to/jdk-17
export PATH="$JAVA_HOME/bin:$PATH"
APK=/path/to/app-arm64-release.apk
```

## 1. Source

```bash
git status --short          # only the changes you meant to make
git log --oneline -6
pnpm install --frozen-lockfile
pnpm check                  # 0 errors
pnpm test                   # vitest
```

Two `svelte-check` warnings are pre-existing and inherited from upstream
(`public/sw.js` and `src/ts/rpack/rpack_js.js` — "would overwrite input file").
**A new error is a failure.**

Rust:

```bash
cd src-tauri && cargo check --features tauri/custom-protocol && cd ..
```

## 2. The frontend bundle

```bash
# no source maps: `pnpm run build` adds --sourcemap, which puts ~85 MB of
# .js.map into the .so and leaks your sources
find dist -name '*.map' | wc -l        # must be 0

# the bundled embedding model must be in dist/
find dist/models -type f | wc -l        # 6 (4 model files + LICENSE + README)
du -sh dist/models                      # ~23.7 MB
```

## 3. The library and the APK

```bash
SO=src-tauri/target/aarch64-linux-android/release/librisuai_lib.so
ls -l "$SO"
# ~84–85 MB with the bundled MiniLM. Over 100 MB means sourcemaps leaked in:
# you built with `pnpm run build` instead of `pnpm tauribuild`.
```

Tauri compresses the frontend assets before embedding them in the `.so`, so
**grepping the `.so` for JS plaintext finds nothing** — that check is
constantly 0 and proves nothing. To confirm the new code is in the package,
check the timestamps and look for a string that only exists in the new build:

```bash
ls -l src/ts/globalApi.svelte.ts
find dist -type f -printf '%T@ %p\n' | sort -n | tail -1
grep -rl 'a-string-from-this-release' dist/assets/*.js | head -1
```

Then check the APK itself:

```bash
unzip -l "$APK" | grep 'lib/arm64-v8a/librisuai_lib.so'   # must exist
unzip -t "$APK" | tail -1                                  # "No errors detected"
```

## 4. Signing

```bash
"$ANDROID_HOME/build-tools/34.0.0/apksigner" verify --verbose --print-certs "$APK"
```

* must print `Verifies`
* must print `Verified using v2 scheme (APK Signature Scheme v2): true`
* the certificate SHA-256 **must be identical to the previous release**. A
  different keystore means existing installs cannot be upgraded.

Keep the keystore backed up somewhere safe. Losing it means you can never ship
another update to the installs that already exist.

Also check that the release build has **no** WebView remote debugging:

```bash
unzip -p "$APK" lib/arm64-v8a/librisuai_lib.so | strings | grep -c setWebContentsDebuggingEnabled
# must be 0
```

(An emulator cannot answer this — `userdebug` images enable WebView debugging
for every app. Use a user build on a real device and look for
`webview_devtools_remote_<pid>` in `/proc/net/unix`, or use the static check
above.)

## 5. Version numbers

The Android `versionCode` is derived from `src-tauri/tauri.conf.json` →
`version` as `major * 1000000 + minor * 1000 + patch`
(`2026.10.300` → `2026010300`). `android/build-apk.ps1` writes it into
`gen/android/app/tauri.properties` on every run.

If you build by hand, you must keep that file in sync — it is a one-off
snapshot written by `tauri android init`, and the packaging path bypasses the
Tauri CLI, so a stale value produces "I bumped the version but the APK still
has the old versionCode".

```bash
cat src-tauri/gen/android/app/tauri.properties
# tauri.android.versionName=2026.10.300
# tauri.android.versionCode=2026010300
```

There are **four** places the version lives; missing one shows a wrong version
somewhere:

| Where | What it drives |
|---|---|
| `src-tauri/tauri.conf.json` → `version` | the APK's `versionName` / `versionCode` |
| `src-tauri/gen/android/app/tauri.properties` | the same, as Gradle sees it (generated) |
| `src/ts/storage/database.svelte.ts` → `appVer` | the `Version …` label in the main UI |
| `version.json` | the first line of the error dialog (`Risu version`) |

To check what is actually installed, look at *Settings → App info*. The
`versionCode` must be **higher** than the old build's, otherwise the new build
either refuses to install or is indistinguishable from the old one.

## 6. On-device smoke test

At minimum:

1. Cold start reaches the main UI (no black screen, no ANR).
2. Open a character, send a message, and **get a reply or a clear error** —
   never a silent infinite wait.
3. The settings page opens and saves (the fs plugin path works).
4. Kill the process and cold start once more (this exercises the
   `waitPageSettled` fallback).

## 7. Emulator verification

Required whenever you touched the request, timeout or network code. It runs
the real APK against the real functions.

| Check | Expected |
|---|---|
| cold start | reaches the first-run screen; logcat has no `FATAL EXCEPTION`, no `Fatal signal`, no ANR |
| real endpoint: `globalFetch` / `fetchNative` / `requestChatData` | all three succeed (reference 1.4 s / 1.0 s / 2.1 s) |
| black-hole endpoint, non-streaming | `fail` + `noRetry: true` after ≈180 s, and the server log shows **one** accepted connection |
| black-hole endpoint, streaming | ≈75 s, `No response from the server after 75 seconds…` |
| abort while pending | returns `Aborted` immediately, the server connection closes |
| embedding model (if `transformers.ts` or the embedding code changed) | succeeds; < 3 s when cached; **no** request to the mirror or to Hugging Face in the network log |
| custom embedding (if `hypamemory.ts` changed) | succeeds; against a counting fake server, the first call sends two requests (without and with `input_type`), every later call sends one |
| UI level: Playground → Embedding → RUN, with the mirror and Hugging Face blocked | passes: two scores within seconds of the cold start, **zero** outbound requests |
| the shipped build has no devtools | static check in §4 |

Clean up afterwards: `adb shell pm clear <package>`, and kill the emulator.

**The emulator cannot test the phone's network.** The on-device smoke test in
§6 still has to be done on a real phone.

## 8. Legal and third-party

* [ ] The build's legal documents are configured the way your distribution
      requires — see [LEGAL.md](LEGAL.md). If you distribute, they must be
      **your** pages, and `VITE_RISU_LEGAL_CONFIGURED=TRUE` must point at them.
* [ ] The third-party notices are intact — [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).
* [ ] The GPL-3.0 obligations are met: the licence, the copyright notices,
      the statement of changes, and the corresponding source.
* [ ] No API key, password or keystore ended up in the repository, in the
      commit messages, or in the APK.

## 9. After shipping

* [ ] Record the change in [CHANGELOG.md](../CHANGELOG.md).
* [ ] Record anything surprising in [TROUBLESHOOTING.md](TROUBLESHOOTING.md).
* [ ] If you touched a file that diverges from upstream, update
      [UPSTREAM-SYNC.md](UPSTREAM-SYNC.md).
* [ ] Publish the APK with its SHA-256 and its size.
* [ ] Keep the previous release's APK around until users have upgraded — it is
      the only rollback path, and it is only installable over the same
      signature.
