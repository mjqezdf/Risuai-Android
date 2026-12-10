# What this fork changed, and why

**English** · [简体中文](UPSTREAM-SYNC.zh-CN.md)

This repository is a fork of [RisuAI](https://github.com/kwaroran/Risuai) that
adds a Tauri 2 Android port. Upstream stays the source of truth for the
desktop and web application.

Every file below is a place where this fork diverges from upstream. Each entry
says **what** changed and **why**, so that a future merge can be reviewed
instead of blindly accepted (or blindly reverted).

When you merge upstream, walk this list and check every entry. The "keep
this" ones are load-bearing: dropping them reintroduces a bug that was painful
to diagnose.

---

## 1. The Android port itself (new code)

| File | What | Why |
|---|---|---|
| `src-tauri/src/lib.rs` | **New.** The whole Rust entry point: plugin registration, the `native_request` / `streamed_fetch` / `cancel_streamed_fetch` commands, and the `on_page_load` hook. | Tauri 2 needs the entry point in a library for the mobile JNI entry point (`#[cfg_attr(mobile, tauri::mobile_entry_point)]`). Upstream keeps it in `main.rs`, which cannot be used on Android. |
| `src-tauri/src/main.rs` | Reduced to `risuai_lib::run()`. | The desktop binary has to call into the library so both targets share one implementation. |
| `src-tauri/Cargo.toml` | `[lib] name = "risuai_lib"`; `devtools` became an opt-in feature; `reqwest` / `oauth2` switched to `rustls-tls`; `tauri-plugin-shell` → `tauri-plugin-opener`; the `devtools`/`protocol-asset` feature list trimmed. | `openssl-sys` cannot be cross-compiled for Android; the shell plugin is desktop-only; `devtools` must not be on in release builds (see `SECURITY.md`). |
| `src-tauri/Cargo.lock` | **New and committed.** | The Android packaging bypasses the Tauri CLI, so the resolved dependency graph has to be pinned for reproducible builds. Upstream ignores `Cargo.lock` at the repo root; this fork ignores only the root one, `src-tauri/Cargo.lock` is tracked. |
| `src-tauri/build.rs` | `cargo:rerun-if-changed=../dist`. | `tauri-build` does not track `frontendDist`. Without this, a manual `cargo build` silently embeds a stale `dist/` — the app then runs yesterday's frontend. **Do not delete.** |
| `src-tauri/capabilities/desktop.json`, `migrated.json` | `shell:default` → `opener:default`; `updater:default` removed from the mobile manifest. | The shell plugin does not exist on mobile; the updater is desktop-only. |
| `src-tauri/gen/schemas/capabilities.json` | Regenerated after the capability changes. | Generated file, but it is committed upstream too. |
| `android/` | **New:** `README.md`, `init-android.sh`, `init-signing.sh`, `build-apk.ps1`, `build-apk.sh`. | The Gradle project itself (`src-tauri/gen/android/`) is machine-specific and git-ignored; these are the portable parts. |
| `public/onnx/` | **New:** the ONNX Runtime Web wasm backend (MIT), plus `LICENSE` and `README.md`. | ONNX Runtime Web otherwise loads its wasm from `cdn.jsdelivr.net`, which many networks cannot reach. |
| `public/models/Xenova/all-MiniLM-L6-v2/` | **New:** the default embedding model, q8 weights only (Apache-2.0), plus `LICENSE` and `README.md`. | See §3. |
| `src/ts/legal.ts` | **New.** The two legal-document URLs, overridable at build time. | A fork that distributes builds needs its own ToS / privacy URLs. |
| `docs/legal/terms.md`, `docs/legal/privacy.md` | **New.** This fork's own Terms of Service and Privacy Policy. | Published by GitHub Pages; see [LEGAL.md](LEGAL.md). |

## 2. Frontend changes in shared files

| File | What | Why |
|---|---|---|
| `src/ts/bootstrap.ts` | `waitPageLoadSettled()` before the first plugin call; `appWindow.maximize()` only on desktop. | **Half of the `tauri #14694` workaround.** On Android the main thread takes the plugin mutex inside `onPageLoaded` while IPC threads hold it for plugin commands → deadlock → black-screen ANR. The Rust side signals `risu-pageload-done`; the JS side waits for it (with a 3 s fallback). **Keep both halves.** |
| `src/ts/globalApi.svelte.ts` | `DEFAULT_API_REQUEST_TIMEOUT_MS = 180_000`; `connectTimeout: 30000` on the Tauri HTTP request; `getTimedOutRequestCount()`; `openUrl` from `plugin-opener` instead of `shell`. | Nothing bounded the request before: the plugin applies no timeout of its own, so a connection that was accepted but never answered left the promise pending forever. `shell` is desktop-only. |
| `src/ts/process/mcp/mcp.ts` | The unreachable stdio-MCP block (after upstream's `throw new Error('stdio MCPs are temporally blocked')`) was removed. | Upstream already blocks stdio MCP servers with that error, so the code below it never ran; removing it is a cleanup, **not** a behaviour change. |
| `src/ts/process/request/request.ts` | `requestChatData` marks an attempt `noRetry` when the timeout counter moved during it. | A timed-out request was retried `requestRetrys` times (default 2) → 3 × 180 s = 9 minutes of silence. |
| `src/ts/process/request/openAI/requests.ts`, `openAI/responses.ts` | `status === 408` → `noRetry`, message not JSON-quoted; retry loop breaks on `noRetry`. | Same reason; 408 is what `globalFetch` returns for a local timeout. |
| `src/ts/process/transformers.ts` | `env.backends.onnx.wasm.wasmPaths = '/onnx/'`; `env.customCache.match` answers the mirror URLs from the bundled model. | See §3. |
| `src/ts/process/memory/hypamemory.ts` | `input_type` is added only after the server asks for it, and remembered per endpoint. | NVIDIA NIM's asymmetric embedding models require `input_type`; OpenAI rejects unknown request fields. |
| `src/ts/update.ts` | `checkRisuUpdate()` returns early on mobile. | The updater plugin is not registered on mobile. |
| `src/ts/util.ts` | `changeFullscreen()` returns early on mobile. | The window plugin rejects those commands on Android, which broke bootstrap. |
| `src/ts/characterCards.ts` | The deep-link import is skipped on mobile. | The deep-link plugin is desktop-only. |
| `src/lib/Others/AlertComp.svelte` | The legal prompt links to `LEGAL_TERMS_URL` / `LEGAL_PRIVACY_URL` instead of hard-coded upstream URLs. | See [LEGAL.md](LEGAL.md). |
| `src/lang/{en,cn,zh-Hant}.ts` | New `errors.requestTimeout(seconds)` message. | A timeout needs a message that says what to do next. |
| `src/ts/storage/database.svelte.ts` | `appVer` bumped. | The in-app version display. |
| `version.json` | Bumped. | The first line of the error dialog. |

## 3. The three things that must survive a merge

### a. The `tauri #14694` deadlock workaround — two halves

`src-tauri/src/lib.rs` (`.on_page_load`) **and** `src/ts/bootstrap.ts`
(`waitPageLoadSettled()`). Neither half works alone.

### b. The request timeout bounds

* `DEFAULT_API_REQUEST_TIMEOUT_MS` in `src/ts/globalApi.svelte.ts`
* `connectTimeout: 30000` on the Tauri HTTP request
* `STREAMED_FETCH_CONNECT_TIMEOUT_SECS` in `src-tauri/src/lib.rs`
* the "do not retry after a timeout" rule in `requestChatData`

The idle timeout in the streaming path only starts once bytes flow, so it does
**not** cover "the endpoint never answered" — that is what the connect timeout
is for.

### c. The bundled model + wasm path

* `env.backends.onnx.wasm.wasmPaths = '/onnx/'`
* `bundledModelFiles` in `src/ts/process/transformers.ts` must list exactly the
  files in `public/models/Xenova/all-MiniLM-L6-v2/`
* `public/onnx/` and `public/models/` must stay in the repository

## 4. Build and CI changes

| File | What | Why |
|---|---|---|
| `.gitignore` | `Cargo.lock` is ignored **at the repo root only**; `src-tauri/Cargo.lock` stays tracked. | Upstream ignores every `Cargo.lock`; this fork needs the Rust one pinned. |
| `.gitattributes` | `.gitignore merge=ours`. | Keeps local ignore tweaks when merging upstream. |
| `package.json` | `@tauri-apps/api` → 2.12.5, `@tauri-apps/plugin-http` → 2.9.0, `@tauri-apps/plugin-opener` added, `@tauri-apps/plugin-shell` removed. | Version pairing with the Rust crates; the shell plugin does not build for Android. |
| `pnpm-lock.yaml` | Regenerated for the above. | |
| `.github/workflows/docker-build.yml`, `github-actions-builder.yml`, `nightly-deploy.yml` | Each publish job is guarded with `if: github.repository == 'kwaroran/Risuai'`. | A fork must not publish to upstream's release channel — the updater artefacts are signed with upstream's key, and a fork's desktop build would then update to upstream's binaries. |
| `.github/workflows/pr-check.yml` | Unchanged from upstream (type check, build, test). | |
| `.github/workflows/android-ci.yml` | **New.** Cross-compiles the Android library and runs the Rust checks. | The interesting half of this fork is Rust code that upstream's CI never compiles. |

## 5. Deliberate behaviour changes (not bugs)

* **stdio MCP servers are disabled — and they were already disabled upstream.**
  `tauri-plugin-shell` does not build for Android, and upstream's stdio MCP
  transport sits behind an unconditional `throw new Error('stdio MCPs are
  temporally blocked')`, so it never ran there either. This fork removed the
  unreachable code below that `throw` and dropped the `plugin-shell`
  dependency in favour of `plugin-opener`. HTTP and SSE MCP servers are
  unaffected. If upstream re-enables stdio MCPs, that `throw` goes away and
  the shell plugin has to come back — desktop-only, via a target-scoped
  dependency.
* **The desktop auto-updater points at upstream's release channel.** The
  endpoint and the public key in `src-tauri/tauri.conf.json` are upstream's and
  are left untouched. A desktop build of this fork therefore offers upstream's
  updates. Android does not auto-update at all (`src/ts/update.ts` returns
  early on mobile).
* **The application identifier is still `co.aiclient.risu`.** Changing it would
  make the Android app a different app than the one users already have
  installed, so it cannot be upgraded in place.

## 6. How to merge upstream

```bash
git remote add upstream https://github.com/kwaroran/Risuai.git
git fetch upstream
git merge upstream/main
```

Then walk §1 – §5 and check every entry. In particular:

1. Both halves of the deadlock workaround are still present.
2. The `devtools` feature is still opt-in.
3. `wasmPaths` and the bundled model file list still match the files on disk.
4. The timeout bounds and the no-retry rule are still there.
5. The publish workflows still carry the `github.repository` guard.
6. `pnpm check` and `pnpm test` pass, and the Android CI job is green.
