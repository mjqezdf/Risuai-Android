# Changelog

This file records the changes of **this fork** (the Android port). The upstream
RisuAI changelog lives with upstream — see the
[upstream releases](https://github.com/kwaroran/Risuai/releases).

Versions follow upstream's `YYYY.MM.patch` scheme so that the Android build and
the desktop build can be told apart at a glance. The Android `versionCode` is
derived from it as `major * 1000000 + minor * 1000 + patch`
(`2026.10.300` → `2026010300`).

## Unreleased

Nothing yet.

## 2026.10.301 — public release

* The fork now publishes **its own Terms of Service and Privacy Policy**
  ([`docs/legal/`](docs/legal/)), served by GitHub Pages, and the build points
  at them through `VITE_RISU_TERMS_URL` / `VITE_RISU_PRIVACY_URL`. Until now the
  in-app legal prompt fell back to upstream's pages while
  `VITE_RISU_LEGAL_CONFIGURED` claimed otherwise — the exact combination
  upstream's notice forbids for a distributed build.
* Two advisories that affect code actually bundled into the APK are fixed:
  `dompurify` 3.4.17 → 3.5.1 (the HTML sanitiser the chat renderer uses) and
  `ws` 8.22.1 → 8.23.1. The self-hosting server's dependencies were updated as
  well. The advisories that remain are development-only, or need a major bump of
  a package upstream owns — see the commit for the breakdown.
* `.mailmap` maps the port's commit author to the account that publishes the
  repository, so the history is attributed correctly without rewriting hashes.

## 2026.10.300 — distribution build

* Release builds no longer enable WebView remote debugging. The `devtools`
  Cargo feature is now opt-in (`src-tauri/Cargo.toml`); the default build leaves
  it off. **Anyone who ships an APK should re-check this** — see
  [SECURITY.md](SECURITY.md).
* Version numbers bumped to `2026.10.300` in `src-tauri/tauri.conf.json`,
  `src/ts/storage/database.svelte.ts` (`appVer`) and `version.json`.

## 2026.10.299

* Cloud embedding providers that run asymmetric models (NVIDIA NIM's
  `nvidia/nemotron-3.5-embed-1b` / `-8b`) reject the request unless
  `input_type` says which side of the similarity search it is. OpenAI itself
  rejects unknown request fields, so `HypaProcesser.getEmbeds` now adds
  `input_type` **only** after the server asked for it, and remembers that
  endpoint for the rest of the session.
* Android build documentation (`android/README.md`) extended with the
  timeout / retry findings.

## 2026.10.298

* The default embedding model (`Xenova/all-MiniLM-L6-v2`, Apache-2.0) is now
  **bundled into the app** (`public/models/`). Previously the first chat with
  long-term memory enabled had to download ~23 MB from `sv.risuai.xyz` with no
  progress shown, and fell back to `huggingface.co` — unreachable from
  mainland China — which surfaced as a bare `TypeError: Failed to fetch`
  *before* the chat request was even sent.
* The ONNX Runtime Web backend is bundled under `public/onnx/` and selected with
  `env.backends.onnx.wasm.wasmPaths = '/onnx/'`, so the wasm no longer has to
  come from `cdn.jsdelivr.net`.
* `version.json` is kept in sync with the app version from this release on.

## 2026.10.297

* API requests are bounded: `DEFAULT_API_REQUEST_TIMEOUT_MS` (180 s) in
  `src/ts/globalApi.svelte.ts` plus `connectTimeout` on the Tauri HTTP request,
  and `STREAMED_FETCH_CONNECT_TIMEOUT_SECS` (75 s) in `src-tauri/src/lib.rs`
  for the streaming path. Before this, a connection that was accepted but never
  answered left the promise pending forever — the user saw "sent a message, no
  reply", with no error and no retry.
* A timed-out request is no longer retried. `requestChatData` retried any
  failure `requestRetrys` times (default 2), which turned one 180 s timeout
  into 9 minutes of silence. `globalFetch` now counts local timeouts and
  `requestChatData` marks the attempt `noRetry`.

## 2026.10.296

* The native library name was unified to `risuai_lib` across `Cargo.toml`, the
  staged `librisuai_lib.so` and the Kotlin `System.loadLibrary` call. A
  mismatch packaged fine and then crashed at launch with
  `UnsatisfiedLinkError` (confirmed from a device bugreport).

## 2026.10.295 — first Android port

* Initial Tauri 2 Android port:
  * `src-tauri/src/lib.rs` extracted from `main.rs` so the same Rust code can be
    used as a desktop binary and as the Android JNI entry point
    (`#[cfg_attr(mobile, tauri::mobile_entry_point)]`).
  * `tauri-plugin-shell` replaced by `tauri-plugin-opener` (the shell plugin is
    desktop-only and does not build for Android).
  * `reqwest` switched to `rustls-tls` — `openssl-sys` cannot be cross-compiled
    for Android.
  * the `tauri #14694` startup deadlock workaround: `on_page_load` in `lib.rs`
    plus `waitPageLoadSettled()` in `src/ts/bootstrap.ts`.
  * mobile guards for the desktop-only plugins (single instance, deep link,
    updater, window maximise, fullscreen).
  * `src-tauri/Cargo.lock` committed so the packaging is reproducible.
  * `android/README.md`, `android/init-android.sh` and
    `android/init-signing.sh`; what a distributor has to disclose legally is
    collected in [docs/LEGAL.md](docs/LEGAL.md).
