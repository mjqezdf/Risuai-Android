# RisuAI — 安卓移植版

[English](README.md) · **简体中文**

<picture>
  <img alt="RisuAI" src="https://raw.githubusercontent.com/kwaroran/Risuai/refs/heads/main/public/logo_typo_small.avif" width="400"/>
</picture>

[![Svelte](https://img.shields.io/badge/svelte-5-red?logo=svelte)](https://svelte.dev/) [![TypeScript](https://img.shields.io/badge/typescript-5.9-blue?logo=typescript)](https://www.typescriptlang.org/) [![Tauri](https://img.shields.io/badge/tauri-2.12-%2324C8D8?logo=tauri)](https://tauri.app/) [![Vite](https://img.shields.io/badge/vite-8-%23646CFF?logo=vite)](https://vite.dev/) [![Tailwind CSS](https://img.shields.io/badge/tailwindcss-4-%2306B6D4?logo=tailwindcss)](https://tailwindcss.com/) [![Android](https://img.shields.io/badge/android-API%2024%2B-3DDC84?logo=android)](https://developer.android.com/)

RisuAI 是一个跨平台的 AI 聊天客户端，支持多家 API、角色卡、世界书、插件、正则脚本、
长期记忆、TTS 等等。本仓库是**加上了 Tauri 2 安卓移植的 fork**。

> **这是 fork。** 它跟随 [kwaroran/Risuai](https://github.com/kwaroran/Risuai)——
> 上游仍然是桌面版和网页版的唯一真相源，新功能和上游 bug 修复请提到那边去。
> 这里负责的是安卓这一侧：Rust 入口、打包、能力矩阵，以及移动端专属的前端兜底。
> 每一处差异和它存在的理由，都列在 [docs/UPSTREAM-SYNC.md](docs/UPSTREAM-SYNC.md)。

## 截图

|            截图 1            |            截图 2            |
| :--------------------------: | :--------------------------: |
| ![Screenshot 1][screenshot1] | ![Screenshot 2][screenshot2] |
| ![Screenshot 3][screenshot3] | ![Screenshot 4][screenshot4] |

[screenshot1]: https://github.com/kwaroran/Risuai/assets/116663078/cccb9b33-5dbd-47d7-9c85-61464790aafe
[screenshot2]: https://github.com/kwaroran/Risuai/assets/116663078/30d29f85-1380-4c73-9b82-1a40f2c5d2ea
[screenshot3]: https://github.com/kwaroran/Risuai/assets/116663078/faad0de5-56f3-4176-b38e-61c2d3a8698e
[screenshot4]: https://github.com/kwaroran/Risuai/assets/116663078/ef946882-2311-43e7-81e7-5ca2d484fa90

## 功能

- **多模型接入**：OpenAI、Claude、Gemini、DeepInfra、OpenRouter、AI Horde、
  Ollama、Ooba、自定义端点……都能用。
- **表情差分**：角色的表情决定聊天里显示哪张图。
- **群聊**：多个角色在同一个对话里。
- **插件**：用第三方插件给自己加功能、加模型供应商。
- **正则脚本**：改写模型输出，拼出你自己的界面。
- **翻译**：输入和输出都能自动翻译。
- **世界书**：让角色记得更多。
- **主题**：Classic、WaifuLike、WaifuCut 三套。
- **提示词编排**：重排提示词、在里面插入扮演、用条件和变量。
- **资源**：图片、音频、视频可以嵌进聊天或当背景。
- **长期记忆**：HypaMemoryV2/V3 压缩、SupaMemory 上下文管理。
- **对手机友好**：安卓版本在这里是一等公民，不是顺手捎带的。

Wiki 在上游：<https://github.com/kwaroran/Risuai/wiki>（还在写）。

## 文档

> 前两篇有中文版，其余目前**只有英文版**。

| 文档 | 用途 |
|---|---|
| [android/README.zh-CN.md](android/README.zh-CN.md) · [English](android/README.md) | **打安卓 APK**——前置条件、一条命令构建、签名、打包流水线 |
| [docs/UPSTREAM-SYNC.zh-CN.md](docs/UPSTREAM-SYNC.zh-CN.md) · [English](docs/UPSTREAM-SYNC.md) | 这个 fork 相对上游改了什么、为什么——合并上游之前先读它 |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | 一个问题出在哪一层，以及怎么读 Android bugreport |
| [docs/RELEASE-CHECKLIST.md](docs/RELEASE-CHECKLIST.md) | 发 APK 之前要逐项验过的东西 |
| [docs/LEGAL.md](docs/LEGAL.md) | 对外分发构建时，ToS / 隐私政策这块的要求 |
| [CONTRIBUTING.md](CONTRIBUTING.md) | 怎么贡献，以及那些会悄悄搞坏安卓构建的错 |
| [SECURITY.md](SECURITY.md) | 怎么报漏洞，以及分发者应当保持的加固项 |
| [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) | 随包分发的第三方二进制的归属 |
| [CHANGELOG.md](CHANGELOG.md) | 这个 fork 的变更记录 |

## 从源码构建

### 前置条件

- Node.js `>=22.13.0` 与 pnpm `11.28.10`
- Rust（stable）——安卓目标用 `rustup target add` 加
- JDK 17、Android SDK（Platform 34、Build-Tools 34.x）、Android NDK r27

```bash
pnpm install
pnpm check          # 类型检查
pnpm dev            # 网页版开发服务器
pnpm tauri dev      # 桌面版
```

### 安卓

生成的 Gradle 工程在 `src-tauri/gen/android`，**故意不提交**——里面是你本机
Cargo registry 和 keystore 的绝对路径。每台机器生成一次：

```bash
pnpm tauri android init      # 生成 src-tauri/gen/android
bash android/init-android.sh # 套上移植版特有的 Gradle 改动
```

然后构建：

```bash
bash android/build-apk.sh                # Linux / macOS
./android/build-apk.ps1                  # Windows
```

两个脚本都会跑完整条流水线——前端、Rust 交叉编译、Gradle——结束时打印 APK
的路径和 SHA-256。完整说明（含怎么签 release）在
**[android/README.md](android/README.md)**。

```powershell
./android/build-apk.ps1 -Abi x86_64   # 模拟器用的包
./android/build-apk.ps1 -Devtools    # 仅供诊断，**绝不能分发**
```

> **带 `-Devtools` 的包绝不能发给别人。** 那个开关会在 release 构建里打开
> WebView 远程调试，任何一台已授权 USB 调试的电脑都能通过它读到 App 的数据——
> 聊天记录、设置、API key 全在里面。详见 [SECURITY.md](SECURITY.md)。

### Docker（网页版自托管）

```bash
curl -L https://raw.githubusercontent.com/kwaroran/Risuai/refs/heads/main/docker-compose.yml | docker compose -f - up -d
```

然后打开 <http://localhost:6001>。

## 社区

- [Discord](https://discord.gg/JzP8tB9ZK8)（上游的社区）

## 许可证

RisuAI 采用 **GNU 通用公共许可证 v3.0** —— 见 [LICENSE](LICENSE)。上游代码的
著作权归其各自作者所有；本 fork 的修改以同一许可证提供。

如果你分发构建产物，GPL 的义务同样适用于二进制：保留声明、说明你改了什么、
并公开对应源码。随包分发的第三方组件列在
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，你必须自己发布的服务条款 /
隐私政策则在 [docs/LEGAL.md](docs/LEGAL.md) 里说明。