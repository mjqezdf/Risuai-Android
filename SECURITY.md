# Security Policy

## Reporting a vulnerability

Please **do not open a public issue** for a security problem.

Report it privately through GitHub's
[private vulnerability reporting](https://docs.github.com/en/code-security/security-advisories/guidelines/reporting-and-writing-information-about-vulnerabilities/privately-reporting-a-security-vulnerability)
on this repository (**Security → Report a vulnerability**). If that is not
enabled for the repository yet, open a regular issue that contains only the
label `[security]` and no technical details, and a maintainer will convert it
into a private advisory.

Please include:

* what an attacker can do,
* the affected version (`versionName` / `versionCode` from the app's
  *Settings → App info*, or `version.json` for a report dialog),
* the steps to reproduce,
* any log excerpt that shows the problem.

You can expect an acknowledgement within a week. Please give the maintainers a
reasonable amount of time to publish a fix before disclosing publicly.

## Scope

This repository is a fork of [RisuAI](https://github.com/kwaroran/Risuai); the
Android port is maintained separately. Security reports about the chat
application itself (plugin sandboxing, DOM sanitisation, chat storage) belong
**upstream** — report those at
[kwaroran/Risuai](https://github.com/kwaroran/Risuai).

Reports that are in scope here:

* the Android packaging and the Rust entry point (`src-tauri/`),
* the capability / plugin permission matrix (`src-tauri/capabilities/`),
* the mobile-specific frontend guards,
* the bundled third-party binaries in `public/onnx/` and `public/models/`.

## Hardening notes for distributors

If you publish builds of this app, these are the properties you are expected to
preserve.

### 1. Release builds must not enable WebView remote debugging

The `devtools` Cargo feature (`src-tauri/Cargo.toml`) turns on Tauri's
`tauri/devtools`, which calls `setWebContentsDebuggingEnabled` on Android —
**even in a release build**. Any computer with USB debugging authorised can
then attach over the Chrome DevTools protocol and read the application's data:
`localStorage`, the chat database, and the API keys stored in them.

The feature is opt-in and off by default. Verify a shipped APK:

```bash
# the string must NOT appear in the shipped library
unzip -p app-arm64-release.apk lib/arm64-v8a/librisuai_lib.so | strings | grep -c setWebContentsDebuggingEnabled
```

(Emulator and `userdebug`/`eng` images enable WebView debugging for *every*
app automatically, so a runtime check on an emulator cannot answer this
question. Use a user build on a real device, or the static check above.)

The build helper turns it on only with an explicit opt-in flag:

```powershell
android\build-apk.ps1 -Devtools   # local diagnostics only, never distribute
```

### 2. Keystores and API keys never belong in the repository

* The release keystore lives outside the repository. `src-tauri/gen/android/` is
  git-ignored; `android/init-signing.sh` writes the keystore path and the
  passwords into `gen/android/gradle.properties`, which is ignored as well.
* API keys belong in the app's settings, not in a build artefact, not in a
  commit message, not in a screenshot.
* If you lose the release keystore you can no longer ship updates to existing
  installs — keep an offline backup.

### 3. The app talks to third-party services

The app is a client. It sends your prompts to whichever model endpoint you
configured, and it can fetch characters, images and models from third-party
hosts (`sv.risuai.xyz`, `huggingface.co`, `cdn.jsdelivr.net`, …). Reviews of
your build should describe this honestly — see [docs/LEGAL.md](docs/LEGAL.md).

### 4. Third-party binaries

`public/onnx/` ships the ONNX Runtime Web backend (MIT) and `public/models/`
ships the MiniLM embedding model (Apache-2.0). Both are pinned to a specific
revision; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the exact
versions and hashes.

## Dependency advisories

GitHub lists open dependency advisories against this repository. That is normal
for a fork of an application this size, and the count is not a measure of the
APK's risk — most of the dependency tree never reaches the device. The ones
that do are fixed here; the ones that do not are left alone.

| Group | Where | Reaches the APK? |
|---|---|---|
| Runtime code bundled by Vite | `pnpm-lock.yaml` → `dist/` | **yes** |
| Build and test tooling | `pnpm-lock.yaml` (dev deps), `server/hono/` | no |
| Desktop-only Rust crates | `src-tauri/Cargo.lock` — `glib`, `zip` (via `tauri-plugin-updater`) | no |
| The TLS stack | `src-tauri/Cargo.lock` — `rustls` 0.21 via `reqwest` 0.11 | **yes** |

Already updated here: `dompurify` — both the direct dependency and the older
copy that `monaco-editor` pins, forced through the `overrides` block in
`pnpm-workspace.yaml` — plus `ws`, and the self-hosting server's `hono` and
`@hono/node-server`.

The one worth a follow-up is `rustls`. `reqwest` is held at 0.11 because
`openssl-sys` cannot be cross-compiled for Android, and 0.11 pulls `rustls`
0.21 / `rustls-webpki` 0.101 with their advisories. `reqwest` 0.12 brings
`rustls` 0.23, but it changes the TLS stack underneath the request path that
the 180 s / 75 s timeouts and the streaming fetch run on — it deserves its own
round of emulator verification, not a line in a dependency commit.

The rest are majors inside packages this project does not own: `tar` under
`onnxruntime-node`, `happy-dom`, `sharp`, `rollup`, and `cross-spawn` under a
development-only chain. Upstream pins the same versions, so bumping them here
would cost a merge conflict per release and change nothing that runs on the
device.

## Known, accepted risks

* The plugin system runs third-party plugin code inside an iframe sandbox.
  Its isolation is upstream's design and is audited there, not here.
* The app stores API keys and chat history unencrypted (at rest) in the app's
  private storage, as upstream does. On a rooted or jailbroken device, or from a
  backup, that data is readable. The upstream updater and the OS keystore are
  not used to protect it.
* A build with the `devtools` feature enabled is **not** a secure build; see
  above.
