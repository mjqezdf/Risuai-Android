# Contributing to the RisuAI Android port

Thanks for helping out. This repository is a **fork of
[RisuAI](https://github.com/kwaroran/Risuai)** that adds a Tauri 2 Android port.
The two are related but not the same project:

* **Upstream [`kwaroran/Risuai`](https://github.com/kwaroran/Risuai)** is the source of
  truth for the desktop and web application. Feature work, upstream bug fixes and
  most day-to-day development happen there.
* **This repository** owns the Android port: the Rust entry point, the Android
  Gradle packaging, the capability/plugin matrix, and the mobile-specific
  frontend guards.

If you want to add a chat feature, fix the web app, or change the plugin system
in a way that does not involve Android, please contribute **upstream**. If you
want to make the Android app work better, contribute **here**.

---

## Table of contents

- [Getting set up](#getting-set-up)
- [Repository layout](#repository-layout)
- [Making a change](#making-a-change)
- [Checks you must pass](#checks-you-must-pass)
- [Building the Android APK](#building-the-android-apk)
- [Keeping the fork in sync with upstream](#keeping-the-fork-in-sync-with-upstream)
- [Legal documents](#legal-documents)
- [Reporting a bug](#reporting-a-bug)

---

## Getting set up

Requirements:

| Tool | Version | Notes |
|---|---|---|
| Node.js | `>=22.13.0` | see `package.json` → `engines` |
| pnpm | `11.28.10` | `corepack enable` or `npm i -g pnpm@11.28.10` |
| Rust | stable | plus the Android targets, see below |
| JDK | 17 | required by Gradle |
| Android SDK | Platform 34, Build-Tools 34.x | set `ANDROID_HOME` |
| Android NDK | r27 (27.0.12077973) | set `ANDROID_NDK_HOME` |
| Python 3 | any recent | used by the helper scripts in `android/` |

```bash
pnpm install
pnpm check          # type check, must be 0 errors
pnpm dev            # web dev server
```

For the Android toolchain targets:

```bash
rustup target add aarch64-linux-android x86_64-linux-android
```

> The Rust **host** toolchain may be GNU or MSVC. MSVC needs the Visual Studio
> Build Tools; GNU (MinGW) does not. Either works — the Android cross-compile
> always uses the NDK's clang, never the host linker.

## Repository layout

```
src/                     frontend (Svelte 5 + TypeScript) — shared with upstream
src-tauri/
  src/lib.rs             the Rust entry point: plugins, commands, page-load hook
  src/main.rs            desktop binary; calls risuai_lib::run()
  capabilities/          Tauri permission manifests (desktop / mobile)
  Cargo.lock             committed on purpose (reproducible packaging)
android/
  README.md              the Android build guide
  build-apk.ps1          one-command APK build (Windows / PowerShell)
  build-apk.sh           one-command APK build (Linux / macOS)
  init-android.sh        post-processes a freshly generated gen/android project
  init-signing.sh        wires your own release keystore into gen/android
docs/
  UPSTREAM-SYNC.md       what diverged from upstream, and why
  TROUBLESHOOTING.md     how to read an Android bugreport, layer by layer
  RELEASE-CHECKLIST.md   what to verify before shipping an APK
  LEGAL.md               ToS / privacy requirements for anyone distributing a build
docs/legal/              this fork's own Terms of Service and Privacy Policy
public/models/           the bundled embedding model (Apache-2.0)
public/onnx/             the bundled ONNX Runtime Web backend (MIT)
```

## Making a change

1. **Open an issue first** for anything larger than a bug fix, so the design
   does not have to be thrown away later.
2. Branch off `main`.
3. Keep the change focused. Android-specific and upstream-shared code live in
   the same files; try not to mix an upstream behaviour change with an Android
   workaround in one commit.
4. If you touch a file that this fork diverges on, say in the PR description
   *which* upstream behaviour you changed and *why* — see
   [docs/UPSTREAM-SYNC.md](docs/UPSTREAM-SYNC.md) for the list of such files.
5. Format with Prettier (`pnpm exec prettier --write <files>`) and make sure
   `pnpm check` is clean.

### Commit messages

```
fix(android): keep WebView remote debugging off in release builds
feat(android): bundle the default MiniLM embedding model
docs(android): record the tauri #14694 deadlock workaround
```

Scope `android` for port-specific changes, omit it for upstream-compatible ones.

## Checks you must pass

```bash
pnpm install --frozen-lockfile
pnpm check          # svelte-check: 0 errors
pnpm test           # vitest
pnpm build          # vite build (the web target)
```

`pnpm check` currently reports two pre-existing warnings
(`public/sw.js` and `src/ts/rpack/rpack_js.js` "would overwrite input file").
Those are inherited from upstream and are **not** a failure; a new error is.

Rust:

```bash
cd src-tauri
cargo check --features tauri/custom-protocol
```

CI runs both (`pr-check.yml` and `android-ci.yml`).

### Things that will silently break the Android build

These are the mistakes this port has already made once. Please read
[android/README.md](android/README.md) → *Gotchas* before touching the build.

* **Do not use `pnpm run build` for an APK.** It adds `--sourcemap`, which puts
  ~85 MB of `.js.map` into the `.so` and leaks your source. Use `pnpm tauribuild`.
* **Do not delete the `rerun-if-changed=../dist` line in `src-tauri/build.rs`.**
  Without it a manual `cargo build` embeds a stale `dist/`.
* **The native library name must be `risuai_lib` in all three places**
  (`Cargo.toml` `[lib] name`, the staged `librisuai_lib.so`, and the Kotlin
  `System.loadLibrary` call the Gradle task regenerates). A mismatch packages
  fine and then dies at launch with `UnsatisfiedLinkError`.
* **Keep the npm and Cargo plugin versions in step.** `@tauri-apps/plugin-http`
  and `tauri-plugin-http` must be the same version; a mismatch only shows up at
  runtime as `missing client-config header`.
* **Never ship a build with the `devtools` feature enabled.** It turns on WebView
  remote debugging in release builds, so any computer with USB debugging
  authorised can read the app's data over the Chrome DevTools protocol.

## Building the Android APK

Full instructions: [android/README.md](android/README.md).

Quick start on Windows:

```powershell
pnpm tauri android init          # scaffold src-tauri/gen/android (git-ignored)
bash android/init-android.sh     # apply the port-specific Gradle tweaks
android\build-apk.ps1            # frontend + Rust + Gradle, arm64 release
```

On Linux / macOS:

```bash
pnpm tauri android init
bash android/init-android.sh
bash android/build-apk.sh
```

`src-tauri/gen/android/` is **not committed** — it contains absolute paths into
your local Cargo registry and your keystore. Every contributor generates their
own copy. Never commit it, never commit a keystore, never commit a password.

## Keeping the fork in sync with upstream

```bash
git remote add upstream https://github.com/kwaroran/Risuai.git
git fetch upstream
git merge upstream/main
```

After every merge, re-check the touch points listed in
[docs/UPSTREAM-SYNC.md](docs/UPSTREAM-SYNC.md). They are not cosmetic:

* the `tauri #14694` page-load deadlock workaround is **two halves** — the
  `on_page_load` hook in `src-tauri/src/lib.rs` and `waitPageLoadSettled()` in
  `src/ts/bootstrap.ts`. Removing one half reintroduces the black-screen ANR.
* the `devtools` feature must stay opt-in.
* `wasmPaths = '/onnx/'` must survive, and the bundled model file list in
  `src/ts/process/transformers.ts` must stay in sync with
  `public/models/Xenova/all-MiniLM-L6-v2/`.
* the request timeout bounds (`DEFAULT_API_REQUEST_TIMEOUT_MS`,
  `STREAMED_FETCH_CONNECT_TIMEOUT_SECS`) and the "do not retry after a timeout"
  rule must survive.

If upstream fixes `tauri#14694` or unifies the HTTP plugin protocol, the
workarounds can be dropped — remove both halves at once.

## Legal documents

Upstream requires that a fork which distributes builds carries **its own** Terms
of Service and Privacy Policy. If you publish an APK or a self-hosted instance
to other people, read [docs/LEGAL.md](docs/LEGAL.md) and host your own pages
before you set `VITE_RISU_LEGAL_CONFIGURED=TRUE`. This fork's own pair lives in
[`docs/legal/`](docs/legal/) — copy it and replace the repository URLs.

## Reporting a bug

Use the issue templates. For security problems, do **not** open a public issue —
follow [SECURITY.md](SECURITY.md).

## License

This fork is GPL-3.0, like upstream. Contributions are accepted under the same
license. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
