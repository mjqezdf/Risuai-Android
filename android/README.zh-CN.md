# 打安卓 APK

[English](README.md) · **简体中文**

这个 fork 提供 RisuAI 的 Tauri 2 安卓移植。

安卓的 Gradle 工程在 `src-tauri/gen/android`，**不**提交：`tauri android init`
会往里面写跟机器绑定的路径（比如 `tauri.settings.gradle` 把 `:tauri-android`
指向你本地的 Cargo registry，`gradle.properties` 里放着你的 keystore 口令），
所以每个贡献者都生成自己的一份。

`gen/` 之外的东西——Rust 入口、capability 清单、前端补丁——都是提交的，且跨平台。

- [快速开始](#快速开始)
- [前置条件](#前置条件)
- [一次性生成工程](#一次性生成工程)
- [签名](#签名)
- [构建脚本做了什么](#构建脚本做了什么)
- [分发前的法律文件](#分发前的法律文件)
- [这个移植已经踩平的坑](#这个移植已经踩平的坑)
- [已知限制](#已知限制)

## 快速开始

```bash
pnpm install
pnpm tauri android init          # 生成 src-tauri/gen/android
bash android/init-android.sh     # 套上移植版特有的 Gradle 改动
bash android/build-apk.sh        # 前端 + Rust + Gradle -> APK
```

Windows 上用 PowerShell 那份，而不是 shell 那份：

```powershell
pnpm install
pnpm tauri android init
bash android/init-android.sh
.\android\build-apk.ps1
```

两个脚本跑完都会打印 APK 的路径、大小和 SHA-256。

| 参数（`.sh`） | 参数（`.ps1`） | 作用 |
|---|---|---|
| `--abi x86_64` | `-Abi x86_64` | 改打模拟器用的 ABI，而不是 arm64 |
| `--skip-frontend` | `-SkipFrontend` | 复用现有的 `dist/` |
| `--skip-rust` | `-SkipRust` | 复用现有的 `librisuai_lib.so` |
| `--devtools` | `-Devtools` | **仅供诊断**——打开 WebView 远程调试，绝不能分发 |

脚本要求 `PATH` 上有 `node` 和 `pnpm`（或 `corepack`）、JDK 17、Android SDK
（`ANDROID_HOME`）、NDK r27（`ANDROID_NDK_HOME`），以及装了安卓目标的 Rust
工具链（`rustup target add aarch64-linux-android`）。

## 前置条件

| 工具 | 版本 / 说明 |
|---|---|
| Node.js | `>=22.13.0`（见 `package.json` 的 engines） |
| pnpm | `11.28.10`（`corepack enable` 或 `npm i -g pnpm@11.28.10`） |
| Rust | stable，另加 `aarch64-linux-android` 和/或 `x86_64-linux-android` 目标（`rustup target add ...`） |
| Android SDK | Platform 34、Build-Tools 34.x，设好 `ANDROID_HOME` |
| Android NDK | r27（27.0.12077973），设好 `ANDROID_NDK_HOME` / `NDK_HOME` |
| JDK | 17 |
| Python 3 | `init-android.sh` 和 `init-signing.sh` 用到 |

## 一次性生成工程

```bash
pnpm install
pnpm tauri android init          # 生成 src-tauri/gen/android
```

`init` 之后，把临时塞进 release build type 的 debug 标记去掉，否则发出去的包
是可调试的：

```bash
bash android/init-android.sh     # 幂等：每次重新 init 之后再跑一遍
```

这个脚本只改 `gen/android/app/build.gradle.kts`，绝不动你的 Cargo 或前端源码。

## 签名

生成一次 release keystore，然后把它绑到生成的工程上。keystore 和口令写进
已 git-ignore 的 `gen/android/gradle.properties`，永远不进仓库。

```bash
keytool -genkeypair -keystore /path/to/risuai-release.jks -alias risuai \
  -keyalg RSA -keysize 4096 -validity 36500 \
  -storepass '...' -keypass '...' -dname "CN=RisuAI, OU=Mobile, O=RisuAI, C=US"

android/init-signing.sh \
  --store-file /path/to/risuai-release.jks --key-alias risuai \
  --store-password '...' --key-password '...'
# 或者：export RISU_STORE_FILE/RISU_KEY_ALIAS/RISU_STORE_PASSWORD/RISU_KEY_PASSWORD
```

`init-signing.sh` 会加上 `signingConfigs.release` 块并绑到 release build type。
`--store-file` 里请用正斜杠（Java properties 把 `\` 当转义符）。备份这个
`.jks`：丢了就意味着你无法再给已经装过的用户发更新。另一个选择是保留
debug 签名的构建，事后用
[uber-apk-signer](https://github.com/patrickfav/uber-apk-signer) 给 APK 重新签名。

## 构建脚本做了什么

流水线分三段：

```
dist/  ──vite build──►  src-tauri/build.rs 把 ../dist 注册成 cargo 的重跑触发
                        条件，所以手动 cargo build 也嵌不进过期的 dist
                            │
                            ▼
             cargo build --target aarch64-linux-android \
                  --features tauri/custom-protocol --lib --release
                            │
                            ▼  tauri-build 把 dist 嵌进 .so
              librisuai_lib.so  ──copy──►  gen/android/app/src/main/jniLibs/arm64-v8a/
                            │
                            ▼
                 gradlew :app:assembleArm64Release -x rustBuildArm64Release
                            │
                            ▼
                     app-arm64-release.apk
```

Rust 那一步在 Gradle 里对应的任务是 `rustBuildArm64Release`；既然库是我们自己
编的，就得告诉 Gradle 跳过它（`-x rustBuildArm64Release`），否则它会再跑一遍
cargo。

脚本还会按 `src-tauri/tauri.conf.json` 里的版本重写
`gen/android/app/tauri.properties`，因为那个文件是 `tauri android init` 写下的
一次性快照，而这条打包路径绕过了 Tauri CLI——不重写的话，改了版本号，
APK 的 `versionName` / `versionCode` 不会变。

### 手工一条条跑

如果你想分步执行（或者在脚本那套工具链探测不适用的机器上），步骤如下。

**1. 前端**

```bash
npx vite build                  # 不带 source map，与 APK 里嵌的一致
```

重编了前端就必须重编 Rust crate——见 `src-tauri/build.rs`，它把 `../dist`
注册成 cargo 的重跑触发条件，因为 `tauri-build` 自己不跟踪 `frontendDist`。

**2. Rust 静态库**

把 Cargo 指向 NDK 工具链。Windows（Git Bash）上链接器包装是 `.cmd` 文件：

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

macOS / Linux 上同样的变量指向不带扩展名的 `.../clang`、`.../clang++`、
`.../llvm-ar`。

这些变量漏了，Cargo 会**悄悄**回退到宿主机的 MinGW/GNU 链接器，然后报一堆
看不懂的错。

**3. 摆放 `.so`**

```bash
mkdir -p src-tauri/gen/android/app/src/main/jniLibs/arm64-v8a
cp src-tauri/target/aarch64-linux-android/release/librisuai_lib.so \
   src-tauri/gen/android/app/src/main/jniLibs/arm64-v8a/
```

摆放后的文件名必须等于 `lib` + `Cargo.toml` 里的 `[lib] name` + `.so`（安卓
Kotlin 侧调用 `System.loadLibrary("<name>")`，而 Rust 的 Gradle 任务会按清单
重新生成那个调用）。名字对不上照样能打包，但启动时才炸
`dlopen failed: library "lib<name>.so" not found`——一个字一个字地对；
`risuai` 和 `risurai` 只差一个 `r`，很容易看错。

Tauri 的 assets 目录（`src-tauri/gen/android/app/src/main/assets`）可以空着：
前端的 `dist/` 是由 `tauri-build` 嵌进 `.so` 里的。

**4. Gradle**

```bash
cd src-tauri/gen/android
rm -rf app/build/outputs      # 防止增量打包的 zip 填充把 APK 撑大
JAVA_HOME=/path/to/jdk-17 \
ANDROID_HOME="$HOME/App/Sdk" \
./gradlew :app:assembleArm64Release -x rustBuildArm64Release
```

打模拟器包用 `assembleX86_64Release` / `-x rustBuildX86_64Release`。

## 分发前的法律文件

上游要求对外分发构建的 fork 自带服务条款与隐私政策（见
`src/lib/Others/Legal.svelte`）。自己把这些页面托管起来，把
`VITE_RISU_TERMS_URL` / `VITE_RISU_PRIVACY_URL`（或 `src/ts/legal.ts`）指过去，
保证登录 / 调用 API 之前仍然弹出 ToS 提示，然后才带
`VITE_RISU_LEGAL_CONFIGURED=TRUE` 构建。可以拿去改的文本在
[`docs/legal/terms.md`](../docs/legal/terms.md) 和
[`docs/legal/privacy.md`](../docs/legal/privacy.md)——那是本 fork 自己的成品，
不是给你的法律意见。完整清单在 [../docs/LEGAL.md](../docs/LEGAL.md)。

**URL 还指着上游页面的时候，绝不要设 `VITE_RISU_LEGAL_CONFIGURED=TRUE`。**
那等于一边声称这个构建有自己的法律文件，一边链到别人的页面上。

## 这个移植已经踩平的坑

* **卡住的请求以前会永远挂着，而且毫无提示。** 以前没有任何东西给 API 请求
  设上界：`globalFetch` 只对本地网络路由设 `requestTimeoutMs`，而
  `@tauri-apps/plugin-http` 自己不设任何超时，于是一个被接受但永不应答的连接
  （死掉的本地代理、被黑洞掉的 VPN 路由）会让 promise 一直 pending——用户看到
  的就是"我发了消息，没有回复"，既没有报错也不会重试，直到把 App 划掉。这是从
  一台设备的 bugreport 里诊断出来的：App 的请求确实发出去了（API 端点解析成功、
  对 443 发起了 connect），之后该 uid 在 4.5 分钟里再无任何网络活动，而进程
  一直活着。现在有两道上界，合并上游时两个都要留：
  `src/ts/globalApi.svelte.ts` 里的 `DEFAULT_API_REQUEST_TIMEOUT_MS`（外加插件
  请求上的 `connectTimeout`），以及 `src-tauri/src/lib.rs` 里的
  `STREAMED_FETCH_CONNECT_TIMEOUT_SECS`（那个 600 秒的空闲超时要有字节流动之后
  才开始计时，所以它从没覆盖过这种情况）。
* **以前超时还会重试，把 3 分钟变成 9 分钟。** 上面那道界让请求失败了，但
  `requestChatData` 会把任何普通失败重试 `requestRetrys` 次（默认 2），而任何
  供应商都说不清*为什么*失败——它们一律把失败的 fetch 折成 `{ type: 'fail' }`。
  碰上一条死路由，就是用户看见任何东西之前先等 3 × 180 s，在手机上读起来还是
  "没回复"。现在 `globalFetch` 会统计本地超时（`getTimedOutRequestCount`），
  而 `requestChatData` 在这一回合里计数器动过时就把这次尝试标成 `noRetry`，
  于是走已有的失败快速路径。OpenAI 的 chat-completions 与 Responses 两条路径
  还额外在 `status === 408` 时返回 `noRetry` 且消息不加引号，这同时掐掉了它们
  的工具调用后续循环。在一台模拟器上对着"接受连接但永不应答"的服务器实测：
  只连了 1 次，180.03 s 后报错。超时之后也不再尝试备用模型——这是有意的：
  第二个死端点只会再加一段 3 分钟的沉默。
* **release 构建不再暴露 WebView 远程调试。** `tauri` 依赖以前无条件开着它的
  `devtools` feature，在安卓上即便 release 也会调
  `setWebContentsDebuggingEnabled`：任何一台已授权 USB 调试的电脑都能通过
  Chrome DevTools 协议连上来，读到 App 的数据（localStorage、聊天数据库、
  API key）。现在这个 feature 是 opt-in（`src-tauri/Cargo.toml` 里的
  `devtools = ["tauri/devtools"]`），默认构建不打开。只有在需要跑下面的 CDP
  探针时，才用 `android/build-apk.sh --devtools`（或
  `cargo build --features tauri/custom-protocol,devtools`）出本地诊断包；
  那个包永远不能分发。要确认一个包是干净的，检查 APK 里
  `lib/<abi>/librisuai_lib.so` 的字符串中没有
  `setWebContentsDebuggingEnabled`（`--devtools` 构建里有，分发的那份没有），
  或者在**user build** 的真机上 `adb shell cat /proc/net/unix` 找
  `webview_devtools_remote_<pid>`。模拟器和其它 `userdebug`/`eng` 镜像会对
  所有 App 自动打开 WebView 调试（Chromium 的 `net-debugging.md`），所以它们
  回答不了这个问题。
* **JS ↔ Rust 的插件版本必须配对。** `@tauri-apps/plugin-http` 和
  `tauri-plugin-http` 在不同 release 之间改过 IPC 协议；错配会在客户端报
  `missing client-config header`。`Cargo.toml` 与 `package.json` 保持同步，
  `src-tauri/Cargo.lock` 是提交的。
* **`tauri #14694` 启动死锁。** 主线程在 `onPageLoaded` 期间持有插件互斥锁，
  而 IPC 线程正为插件命令持有它；在安卓上这会死锁成黑屏 ANR。`lib.rs` 用
  `on_page_load` 发出页面加载完成的信号，`bootstrap.ts` 把第一批插件调用推迟到
  信号之后。合并上游时两半都要留。
* **transformers.js 的 wasm 后端。** ONNX Runtime Web 默认从
  `cdn.jsdelivr.net` 拉，有些网络到不了；现在从 `public/onnx/` 打包出
  `/onnx/*`，用 `env.backends.onnx.wasm.wasmPaths` 指定。
* **本地向量模型以前要一次性下载，而它失败的样子像聊天 bug。** 长期记忆
  （HypaMemory）默认用 `MiniLM`，一个 transformers.js 首次使用时会去拉的 ONNX
  模型：先试 `https://sv.risuai.xyz/transformers/<model>/`，再试
  `https://huggingface.co`（中国大陆不可达）。缺了那约 23 MB 权重，开着记忆的
  聊天会在构建提示词阶段直接死在 `transformers.web-*.js` 抛出的
  `TypeError: Failed to fetch` 上——聊天请求根本没发出去——而下载过程没有任何
  进度提示，所以第一次看起来就像卡死。现在模型随包发在
  `public/models/Xenova/all-MiniLM-L6-v2/`（Apache-2.0），`initTransformers()`
  用包内文件响应镜像 URL，这算作缓存命中，于是不会尝试下载。它在安卓上确实能跑：
  单线程 wasm，因为 WebView 不是跨源隔离的、没有 `SharedArrayBuffer`。只内置了
  q8 权重；其它 dtype 和别的模型仍然要下载。复现过程与实测数据在
  [../docs/TROUBLESHOOTING.md](../docs/TROUBLESHOOTING.md) §3.4。在 WebView 里
  不要选 `...GPU` 系列的向量变体：`requestAdapter()` 返回 null 时，ONNX Runtime
  会直接报错，而不是回退到 wasm。
* **跑非对称模型的云端向量供应商（NVIDIA NIM）。** "自定义（OpenAI 兼容）"
  向量只发 `{ input, model }`。NVIDIA 免费的
  `nvidia/nemotron-3.5-embed-1b` / `-8b` 会回
  `400 'input_type' parameter is required for asymmetric models`，而 OpenAI 本身
  拒绝未知的请求字段，所以 `input_type` 不能对所有人加。现在
  `HypaProcesser.getEmbeds` 在服务端要求时，会带
  `input_type: 'query'`（相似度检索）或 `'passage'`（`embedDocuments`）重试一次，
  并在本次会话剩余时间里直接对那个端点带上它。用模拟器构建对 NVIDIA 实测过，
  也用一个会记录请求的本地假服务器验过。NVIDIA 另外还列着的那些向量模型
  （`embed-qa-4`、`arctic-embed-l`、`nv-embedqa-mistral-7b-v2` 等）返回
  404 "Not found for account"。已存的记忆向量没有标注是哪个模型产出的，所以换
  向量模型意味着要么新开对话、要么重建记忆。
* **嵌进去的前端会是旧的。** `tauri-build` 不会因为 `dist` 变化而重跑；
  `src-tauri/build.rs` 补上了这个触发条件。没有它，手动 `cargo build` 会悄悄
  嵌进旧的 `dist/`。

### 没有设备时怎么验证超时

给模拟器出包（`android/build-apk.sh --abi x86_64`，或
`./android/build-apk.ps1 -Abi x86_64`），装上，然后让请求打向一个"接受连接但
永远不回任何字节"的回环 TCP 服务器（模拟器访问宿主机用 `10.0.2.2`）。预期：
非流式在约 180 s 后失败并报 `Request timed out after 180s …`，且服务器只看到
**1 条**连接；流式在约 75 s 后失败并报
`No response from the server after 75 seconds …`。release 构建不带 WebView 远程
调试（见上面 `devtools` 那条），所以当你想从 devtools 协议直接调 App 自己的
`globalFetch` / `fetchNative` / `requestChatData`、而不是点界面时，给
`android/build-apk.sh` 加 `--devtools`（或给 cargo 传
`--features tauri/custom-protocol,devtools`）。那个诊断包只用于本地探测。
完整流程在 [../docs/RELEASE-CHECKLIST.md](../docs/RELEASE-CHECKLIST.md) §7。

## 已知限制

* **stdio MCP 服务器是关着的——而且上游本来就关着。** stdio 传输建在
  `tauri-plugin-shell` 之上，而它编不过安卓；上游那份实现又卡在一句无条件的
  `throw new Error('stdio MCPs are temporally blocked')` 后面，所以在那边也从来
  没跑过。本 fork 删掉了那句 `throw` 之下的不可达代码。HTTP 和 SSE 的 MCP
  服务器不受影响。
* **桌面版自动更新指向上游的发布渠道。** `src-tauri/tauri.conf.json` 里的端点
  和公钥都是上游的，没有动过，所以本 fork 的桌面构建会提示上游的更新。安卓完全
  不自动更新。
* **应用标识仍然是 `co.aiclient.risu`。** 改掉它，安卓版就成了和用户已装的完全
  不同的一个 App，没法覆盖升级。
* **只构建 arm64 和 x86_64。** 没有 32 位 ABI。
* **`devtools` 诊断包绝不能分发。** 见 [../SECURITY.md](../SECURITY.md)。

## 跟上上游

从 `https://github.com/kwaroran/Risuai.git` 拉取，构建前复查这几个接触点：
上面的死锁绕行、插件版本配对、以及 `wasmPaths`。如果上游修好了
tauri#14694 或者统一了插件协议，这些绕行就可以删掉。完整的差异清单，以及每一处
改动的原因，在 [../docs/UPSTREAM-SYNC.zh-CN.md](../docs/UPSTREAM-SYNC.zh-CN.md)。