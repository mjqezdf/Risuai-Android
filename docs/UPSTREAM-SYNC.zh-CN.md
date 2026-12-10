# 本 fork 改了什么，为什么

[English](UPSTREAM-SYNC.md) · **简体中文**

这个仓库是 [RisuAI](https://github.com/kwaroran/Risuai) 的 fork，加上了 Tauri 2
的安卓移植。桌面版和网页版仍然以上游为准。

下面每一条都是本 fork 偏离上游的地方。每条都写清了**改了什么**和**为什么**，
这样以后的合并可以逐条审阅，而不是盲目接受（或盲目回退）。

合并上游时，把这张表走一遍。标着"保留"的那几条是承重的：删掉就等于把当初
费了很大力气才诊断出来的 bug 重新引回来。

---

## 1. 安卓移植本身（新增代码）

| 文件 | 内容 | 原因 |
|---|---|---|
| `src-tauri/src/lib.rs` | **新增。** 整个 Rust 入口：插件注册、`native_request` / `streamed_fetch` / `cancel_streamed_fetch` 三个命令，以及 `on_page_load` 钩子。 | Tauri 2 的移动端 JNI 入口要求入口点放在库里（`#[cfg_attr(mobile, tauri::mobile_entry_point)]`）。上游把它放在 `main.rs`，那种写法在安卓上用不了。 |
| `src-tauri/src/main.rs` | 精简成一句 `risuai_lib::run()`。 | 桌面二进制得调用这个库，两个目标才能共用同一份实现。 |
| `src-tauri/Cargo.toml` | `[lib] name = "risuai_lib"`；`devtools` 改成 opt-in feature；`reqwest` / `oauth2` 换成 `rustls-tls`；`tauri-plugin-shell` → `tauri-plugin-opener`；精简了 `devtools`/`protocol-asset` 的 feature 列表。 | `openssl-sys` 没法交叉编译到安卓；shell 插件只有桌面版；release 构建里 `devtools` 不能开着（见 `SECURITY.md`）。 |
| `src-tauri/Cargo.lock` | **新增并提交。** | 安卓打包绕过了 Tauri CLI，依赖图必须钉死才能复现构建。上游忽略仓库根目录的 `Cargo.lock`；本 fork 只忽略根目录那一个，`src-tauri/Cargo.lock` 是跟踪的。 |
| `src-tauri/build.rs` | `cargo:rerun-if-changed=../dist`。 | `tauri-build` 不跟踪 `frontendDist`。没有这行，手动 `cargo build` 会悄悄把旧的 `dist/` 嵌进去——App 跑的是昨天的前端。**不要删。** |
| `src-tauri/capabilities/desktop.json`、`migrated.json` | `shell:default` → `opener:default`；移动端清单里去掉了 `updater:default`。 | 移动端没有 shell 插件；updater 只有桌面版。 |
| `src-tauri/gen/schemas/capabilities.json` | capability 改动之后重新生成。 | 生成文件，但上游也是提交的。 |
| `android/` | **新增：** `README.md`、`init-android.sh`、`init-signing.sh`、`build-apk.ps1`、`build-apk.sh`。 | Gradle 工程本体（`src-tauri/gen/android/`）跟机器绑定且已 git-ignore；这些是可移植的部分。 |
| `public/onnx/` | **新增：** ONNX Runtime Web 的 wasm 后端（MIT），附 `LICENSE` 和 `README.md`。 | 否则 ONNX Runtime Web 会从 `cdn.jsdelivr.net` 加载 wasm，很多网络到不了那里。 |
| `public/models/Xenova/all-MiniLM-L6-v2/` | **新增：** 默认向量模型，只带 q8 权重（Apache-2.0），附 `LICENSE` 和 `README.md`。 | 见 §3。 |
| `src/ts/legal.ts` | **新增。** 两个法律文档的 URL，构建期可覆盖。 | 要对外分发构建的 fork 得有自己的 ToS / 隐私地址。 |
| `docs/legal/terms.md`、`docs/legal/privacy.md` | **新增。** 本 fork 自己的服务条款与隐私政策。 | 由 GitHub Pages 发布；见 [LEGAL.md](LEGAL.md)。 |

## 2. 共享文件里的前端改动

| 文件 | 内容 | 原因 |
|---|---|---|
| `src/ts/bootstrap.ts` | 第一次调用插件之前先 `waitPageLoadSettled()`；`appWindow.maximize()` 只在桌面执行。 | **`tauri #14694` 绕行的一半。** 安卓上主线程在 `onPageLoaded` 里拿插件互斥锁，而 IPC 线程正为插件命令持有它 → 死锁 → 黑屏 ANR。Rust 侧发出 `risu-pageload-done`，JS 侧等这个信号（带 3 秒兜底）。**两半都要保留。** |
| `src/ts/globalApi.svelte.ts` | `DEFAULT_API_REQUEST_TIMEOUT_MS = 180_000`；Tauri HTTP 请求上的 `connectTimeout: 30000`；`getTimedOutRequestCount()`；`openUrl` 改用 `plugin-opener` 而不是 `shell`。 | 以前没有任何东西给请求设上界：插件自己不设超时，于是一个被接受但永不应答的连接会让 promise 永远挂着。`shell` 只有桌面版。 |
| `src/ts/process/mcp/mcp.ts` | 删掉了不可达的 stdio MCP 代码块（上游那句 `throw new Error('stdio MCPs are temporally blocked')` 之后的部分）。 | 上游本来就已用那个错误挡住 stdio MCP 服务器，所以下面的代码从来没跑过；删它是清理，**不是**行为变更。 |
| `src/ts/process/request/request.ts` | 如果超时计数器在这一回合里动过，`requestChatData` 就把这次尝试标成 `noRetry`。 | 超时的请求原先还会被重试 `requestRetrys` 次（默认 2），于是 3 × 180 s = 9 分钟的沉默。 |
| `src/ts/process/request/openAI/requests.ts`、`openAI/responses.ts` | `status === 408` → `noRetry`，消息不再被 JSON 加引号；重试循环遇到 `noRetry` 就跳出。 | 同样的原因；本地超时时 `globalFetch` 返回的就是 408。 |
| `src/ts/process/transformers.ts` | `env.backends.onnx.wasm.wasmPaths = '/onnx/'`；`env.customCache.match` 用包内的模型响应镜像 URL。 | 见 §3。 |
| `src/ts/process/memory/hypamemory.ts` | 只有服务端主动要，才补 `input_type`，并按端点记住这件事。 | NVIDIA NIM 的非对称向量模型要求 `input_type`；而 OpenAI 会拒绝未知的请求字段。 |
| `src/ts/update.ts` | `checkRisuUpdate()` 在移动端直接返回。 | 移动端没有注册 updater 插件。 |
| `src/ts/util.ts` | `changeFullscreen()` 在移动端直接返回。 | 安卓上窗口插件会拒这些命令，直接让启动流程崩掉。 |
| `src/ts/characterCards.ts` | 移动端跳过 deep-link 导入。 | deep-link 插件只有桌面版。 |
| `src/lib/Others/AlertComp.svelte` | 法律提示里的链接改用 `LEGAL_TERMS_URL` / `LEGAL_PRIVACY_URL`，不再硬编码上游地址。 | 见 [LEGAL.md](LEGAL.md)。 |
| `src/lang/{en,cn,zh-Hant}.ts` | 新增 `errors.requestTimeout(seconds)` 文案。 | 超时得给用户一句"接下来该怎么办"。 |
| `src/ts/storage/database.svelte.ts` | `appVer` 已提升。 | App 内显示的版本号。 |
| `version.json` | 已提升。 | 报错弹窗的第一行。 |

## 3. 合并时必须活下来的三件事

### a. `tauri #14694` 死锁绕行——两半

`src-tauri/src/lib.rs`（`.on_page_load`）**和** `src/ts/bootstrap.ts`
（`waitPageLoadSettled()`）。少一半都不成立。

### b. 请求超时的上下界

* `src/ts/globalApi.svelte.ts` 里的 `DEFAULT_API_REQUEST_TIMEOUT_MS`
* Tauri HTTP 请求上的 `connectTimeout: 30000`
* `src-tauri/src/lib.rs` 里的 `STREAMED_FETCH_CONNECT_TIMEOUT_SECS`
* `requestChatData` 里"超时之后不重试"那条规则

流式路径里的空闲超时**要等有字节流动才开始计时**，所以它覆盖不了
"端点根本没应答"——那个才是连接超时要管的事。

### c. 内置模型 + wasm 路径

* `env.backends.onnx.wasm.wasmPaths = '/onnx/'`
* `src/ts/process/transformers.ts` 里的 `bundledModelFiles` 必须与
  `public/models/Xenova/all-MiniLM-L6-v2/` 里的文件**一一对应**
* `public/onnx/` 和 `public/models/` 必须留在仓库里

## 4. 构建与 CI 改动

| 文件 | 内容 | 原因 |
|---|---|---|
| `.gitignore` | **只在仓库根目录**忽略 `Cargo.lock`；`src-tauri/Cargo.lock` 仍然跟踪。 | 上游忽略所有 `Cargo.lock`；本 fork 需要把 Rust 那份钉死。 |
| `.gitattributes` | `.gitignore merge=ours`。 | 合并上游时保住本地的 ignore 调整。 |
| `package.json` | `@tauri-apps/api` → 2.12.5，`@tauri-apps/plugin-http` → 2.9.0，新增 `@tauri-apps/plugin-opener`，移除 `@tauri-apps/plugin-shell`。 | 与 Rust crate 版本配对；shell 插件编不过安卓。 |
| `pnpm-lock.yaml` | 因上面的改动重新生成。 | |
| `.github/workflows/docker-build.yml`、`github-actions-builder.yml`、`nightly-deploy.yml` | 每个发布 job 都加了 `if: github.repository == 'kwaroran/Risuai'` 守卫。 | fork 绝不能往上游的发布渠道发东西——更新产物是用上游的密钥签的，fork 的桌面构建会因此更新成上游的二进制。 |
| `.github/workflows/pr-check.yml` | 与上游一致（类型检查、构建、测试）。 | |
| `.github/workflows/android-ci.yml` | **新增。** 交叉编译安卓库并跑 Rust 检查。 | 本 fork 有价值的那一半是上游 CI 从来不会编译的 Rust 代码。 |

## 5. 有意的行为差异（不是 bug）

* **stdio MCP 服务器是关掉的——而且上游本来就关着。**
  `tauri-plugin-shell` 编不过安卓，而上游的 stdio MCP 传输就卡在一句无条件的
  `throw new Error('stdio MCPs are temporally blocked')` 后面，所以那边也从来
  没跑过。本 fork 删掉了那句 `throw` 底下的不可达代码，并把 `plugin-shell`
  换成了 `plugin-opener`。HTTP 和 SSE 的 MCP 服务器不受影响。如果哪天上游重新
  启用了 stdio MCP，那句 `throw` 会消失，shell 插件就得加回来——用
  target-scoped 依赖限定在桌面端。
* **桌面版自动更新指向的是上游的发布渠道。** `src-tauri/tauri.conf.json` 里的
  端点和公钥都是上游的，没有动过。所以本 fork 的桌面构建会提示上游的更新。
  安卓完全不自动更新（`src/ts/update.ts` 在移动端直接返回）。
* **应用标识仍然是 `co.aiclient.risu`。** 改掉它，安卓版就成了另一个 App，
  没法覆盖安装在用户已装的版本之上。

## 6. 怎么合并上游

```bash
git remote add upstream https://github.com/kwaroran/Risuai.git
git fetch upstream
git merge upstream/main
```

然后把 §1 – §5 走一遍，逐条核对。尤其注意：

1. 死锁绕行的两半都还在。
2. `devtools` 仍然是 opt-in。
3. `wasmPaths` 和内置模型的文件清单仍然与磁盘上的文件一致。
4. 超时上下界和"超时不重试"的规则还在。
5. 发布类 workflow 仍然带着 `github.repository` 守卫。
6. `pnpm check` 和 `pnpm test` 通过，安卓 CI job 是绿的。