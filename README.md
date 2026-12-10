# RisuAI — Android port

**English** · [简体中文](README.zh-CN.md)

<picture>
  <img alt="RisuAI" src="https://raw.githubusercontent.com/kwaroran/Risuai/refs/heads/main/public/logo_typo_small.avif" width="400"/>
</picture>

[![Svelte](https://img.shields.io/badge/svelte-5-red?logo=svelte)](https://svelte.dev/) [![TypeScript](https://img.shields.io/badge/typescript-5.9-blue?logo=typescript)](https://www.typescriptlang.org/) [![Tauri](https://img.shields.io/badge/tauri-2.12-%2324C8D8?logo=tauri)](https://tauri.app/) [![Vite](https://img.shields.io/badge/vite-8-%23646CFF?logo=vite)](https://vite.dev/) [![Tailwind CSS](https://img.shields.io/badge/tailwindcss-4-%2306B6D4?logo=tailwindcss)](https://tailwindcss.com/) [![Android](https://img.shields.io/badge/android-API%2024%2B-3DDC84?logo=android)](https://developer.android.com/)

RisuAI is a cross-platform AI chat application with multiple API support,
character cards, lorebooks, plugins, regex scripts, long-term memory, TTS and
much more. This repository is a **fork that adds a Tauri 2 Android port**.

> **This is a fork.** It tracks
> [kwaroran/Risuai](https://github.com/kwaroran/Risuai), which remains the
> source of truth for the desktop and web application — feature work and
> upstream bug fixes belong there. What lives here is the Android port: the
> Rust entry point, the packaging, the capability matrix and the
> mobile-specific frontend guards.
> See [docs/UPSTREAM-SYNC.md](docs/UPSTREAM-SYNC.md) for the exact list of
> divergences and why each one exists.

## Screenshots

|         Screenshot 1         |         Screenshot 2         |
| :--------------------------: | :--------------------------: |
| ![Screenshot 1][screenshot1] | ![Screenshot 2][screenshot2] |
| ![Screenshot 3][screenshot3] | ![Screenshot 4][screenshot4] |

[screenshot1]: https://github.com/kwaroran/Risuai/assets/116663078/cccb9b33-5dbd-47d7-9c85-61464790aafe
[screenshot2]: https://github.com/kwaroran/Risuai/assets/116663078/30d29f85-1380-4c73-9b82-1a40f2c5d2ea
[screenshot3]: https://github.com/kwaroran/Risuai/assets/116663078/faad0de5-56f3-4176-b38e-61c2d3a8698e
[screenshot4]: https://github.com/kwaroran/Risuai/assets/116663078/ef946882-2311-43e7-81e7-5ca2d484fa90

## Features

- **Multiple API providers**: OpenAI, Claude, Gemini, DeepInfra, OpenRouter,
  AI Horde, Ollama, Ooba, custom endpoints — and more.
- **Emotion images**: the character's expression drives the picture in the chat.
- **Group chats**: several characters in one conversation.
- **Plugins**: extend the app with your own features and providers.
- **Regex scripts**: rewrite the model's output to build a custom GUI.
- **Translators**: translate input and output automatically.
- **Lorebooks** (world info): let characters remember more.
- **Themes**: Classic, WaifuLike and WaifuCut.
- **Powerful prompting**: reorder the prompt, impersonate inside it, use
  conditions and variables.
- **Assets**: embed images, audio and video, and show them in the chat or as
  the background.
- **Long-term memory**: HypaMemoryV2/V3 compression, SupaMemory context
  management.
- **Mobile friendly**: the Android build is a first-class target here, not an
  afterthought.

The wiki is at <https://github.com/kwaroran/Risuai/wiki> (work in progress).

## Documentation

| Document | What it is for |
|---|---|
| [android/README.md](android/README.md) · [中文](android/README.zh-CN.md) | **Build the Android APK** — prerequisites, the one-command build, signing, the packaging pipeline |
| [docs/UPSTREAM-SYNC.md](docs/UPSTREAM-SYNC.md) · [中文](docs/UPSTREAM-SYNC.zh-CN.md) | What this fork changed relative to upstream, and why — read this before merging upstream |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Which layer a problem lives in, and how to read an Android bugreport |
| [docs/RELEASE-CHECKLIST.md](docs/RELEASE-CHECKLIST.md) | Everything to verify before shipping an APK |
| [docs/LEGAL.md](docs/LEGAL.md) | Terms of Service / Privacy Policy requirements for anyone who distributes a build |
| [CONTRIBUTING.md](CONTRIBUTING.md) | How to contribute, and the mistakes that silently break the Android build |
| [SECURITY.md](SECURITY.md) | How to report a vulnerability, and the hardening a distributor is expected to keep |
| [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) | Attribution for the bundled third-party binaries |
| [CHANGELOG.md](CHANGELOG.md) | What changed in this fork |

## Building

### Prerequisites

- Node.js `>=22.13.0` and pnpm `11.28.10`
- Rust (stable) — the Android targets are added by `rustup target add`
- JDK 17, Android SDK (Platform 34, Build-Tools 34.x), Android NDK r27

```bash
pnpm install
pnpm check          # type check
pnpm dev            # web dev server
pnpm tauri dev      # desktop
```

### Android

The generated Gradle project lives in `src-tauri/gen/android` and is
**intentionally not committed** — it contains absolute paths into your local
Cargo registry and your keystore. Generate it once per machine:

```bash
pnpm tauri android init     # scaffold src-tauri/gen/android
bash android/init-android.sh # apply the port-specific Gradle tweaks
```

Then build:

```bash
bash android/build-apk.sh                # Linux / macOS
./android/build-apk.ps1                  # Windows
```

Both scripts do the whole pipeline — frontend, Rust cross-compile, Gradle —
and print the APK's path and SHA-256 at the end. The full guide, including
how to sign the release, is in **[android/README.md](android/README.md)**.

```powershell
./android/build-apk.ps1 -Abi x86_64   # emulator build
./android/build-apk.ps1 -Devtools    # DIAGNOSTIC build only — never distribute
```

> **Never distribute a `-Devtools` build.** That feature turns on WebView
> remote debugging in release builds, which lets any computer with USB
> debugging authorised read the app's data — chats, settings and API keys.
> See [SECURITY.md](SECURITY.md).

### Docker (web hosting)

```bash
curl -L https://raw.githubusercontent.com/kwaroran/Risuai/refs/heads/main/docker-compose.yml | docker compose -f - up -d
```

Then open <http://localhost:6001>.

## Community

- [Discord](https://discord.gg/JzP8tB9ZK8) (upstream's community)

## License

RisuAI is licensed under the **GNU General Public License v3.0** — see
[LICENSE](LICENSE). The copyright of the upstream code remains with its
respective authors; this fork's modifications are provided under the same
license.

If you distribute a build, the GPL obligations apply to the binary as well:
keep the notices, state your changes, and publish the corresponding source.
The third-party components redistributed inside the app are listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), and the Terms of Service /
Privacy Policy you must publish are described in [docs/LEGAL.md](docs/LEGAL.md).
