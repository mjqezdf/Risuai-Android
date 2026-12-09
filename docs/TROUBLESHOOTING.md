# Troubleshooting the Android app

How to find out *which* layer a problem lives in before changing code. Most of
the time spent on Android bugs is spent in the wrong layer.

## 1. Layer first, then code

| Symptom | Layer | Check first |
|---|---|---|
| Installs but won't open, crashes on launch | JNI / packaging | `UnsatisfiedLinkError`? → are the three native library names in sync? |
| Cold start shows a black screen, ANR, unresponsive | `tauri #14694` deadlock | are `on_page_load` and `waitPageLoadSettled()` both present? |
| "Crashes" while using it | system / real crash | `Historical Process Exit` in the bugreport → read the `reason` (see §4.3) |
| The UI is fine but a message gets no reply | timeout / retry / network | §3, in order: 3.1 → 3.2 → 3.3 |
| File or plugin errors | capabilities / plugin versions | `src-tauri/capabilities/*.json` vs. the plugin versions |
| Translation / embedding model fails to load | transformers.js | "the file was never downloaded" (§3.4) or "the runtime is missing" (is `wasmPaths = '/onnx/'` still there?) |

## 2. The `tauri #14694` startup deadlock (worked around — do not split it)

**Symptom**: a black screen on cold start. The ANR trace shows the main
thread stuck in `prepare_pending_webview` → `<Mutex>::lock_contended`, while
another thread in the same process holds the plugin mutex inside `onPageLoaded`
or waits for it.

**Mechanism**: the main thread needs the plugin store's mutex inside
`onPageLoaded`; IPC threads hold the same mutex while running plugin commands
that themselves wait for the main thread (the fs plugin's scope/path
resolution). A textbook deadlock.

**Both halves are required**:

1. `src-tauri/src/lib.rs` — the `.on_page_load(...)` hook evaluates
   `window.__RISU_PAGELOAD_DONE__ = true` and dispatches a
   `risu-pageload-done` event when the page finished loading. It runs *before*
   the plugin mutex is taken, and the `eval` only executes once the main thread
   has fully returned from `onPageLoaded`.
2. `src/ts/bootstrap.ts` — `waitPageLoadSettled()` waits for that event before
   `loadData()` makes its first plugin call, with a 3 second fallback so the app
   can never be gated forever.

**How to recognise it in a bugreport**: the ANR subject is
`Input dispatching timed out (... is not responding. Waited 5000ms for MotionEvent(action=DOWN))`,
and the stack contains both `RustWebViewClient.onPageFinished` /
`Java_co_aiclient_risu_Rust_onPageLoaded` **and**
`tauri::manager::webview::WebviewManager<...>::prepare_pending_webview`.

## 3. "Sent a message, no reply"

First, know which path the request takes. The chat sends `useStreaming: true`,
but that is ANDed with `db.useStreaming` — and **`useStreaming` has no default
in the database** (`database.svelte.ts` only declares the type), so a fresh
database has `undefined` and the app uses the **non-streaming** path. Only a
user who turned on "streamed responses" gets the streaming path.

| | Non-streaming (default) | Streaming |
|---|---|---|
| Code path | `requestHTTPOpenAI → globalFetch → fetchWithTauri → @tauri-apps/plugin-http` (reqwest) | `fetchNative → Rust streamed_fetch` |
| Timeout | JS side `DEFAULT_API_REQUEST_TIMEOUT_MS = 180 s` (whole request) | Rust side `STREAMED_FETCH_CONNECT_TIMEOUT_SECS = 75 s` (waiting for the headers) |
| How the timeout surfaces | `{ok: false, status: 408}` → `fail` result → `throwError(result)` | **throws** → the chat screen's `catch` → `alertError` |
| Retried? | used to be (see §3.2) | no (the exception bypasses the retry loop) |

### 3.1 Did the request time out?

**Symptom**: you press send, the UI waits forever, **no error, no retry, and
nothing in the fetch log**.

**Cause**: nothing bounded the request. `globalFetch` only passes
`requestTimeoutMs` when `networkRoute === 'local_network'`; the Tauri HTTP
plugin has no timeout of its own; and the streaming idle timeout
(`STREAMED_FETCH_IDLE_TIMEOUT_SECS = 600`) only starts **after the first byte
arrives**, so it cannot cover "the server never answered".

**Fix (both bounds, keep both when merging upstream)**:

* `src/ts/globalApi.svelte.ts`: `DEFAULT_API_REQUEST_TIMEOUT_MS = 180_000` plus
  `connectTimeout: 30000` on the plugin request. A timeout returns
  `status: 408` with a readable message (`language.errors.requestTimeout`).
* `src-tauri/src/lib.rs`: `STREAMED_FETCH_CONNECT_TIMEOUT_SECS = 75`.

`connectTimeout` is reqwest's `connect_timeout` — it covers the **TCP handshake
only**, so it does not kill a slow-but-alive generation.

### 3.2 Was the timeout retried?

With §3.1 in place a dead route fails after 180 s. But `requestChatData`
retried *any* failure `requestRetrys` times (default 2), and no provider can
say *why* it failed (they all fold a failed fetch into `{type: 'fail'}`). That
is 3 × 180 s = 9 minutes before the user sees anything, with no feedback in
between — which reads as "still no reply".

**Fix**: `globalFetch` counts local timeouts (`getTimedOutRequestCount()`);
`requestChatData` snapshots the counter around each attempt and marks the
attempt `noRetry` when it moved, so the existing fail-fast branch is taken. The
OpenAI chat-completions and Responses paths additionally return `noRetry` on
`status === 408` with the message un-quoted, which also stops their tool-call
follow-up loops.

**Trade-off**: a timeout no longer tries the fallback models either. That is
deliberate — a second dead endpoint would only add another silent three
minutes.

### 3.3 Can the phone reach the endpoint?

Three candidates: the endpoint, the app's request path, the phone's network.
Do not change the app before you know which one it is.

1. **Test the endpoint from a PC.** `curl --noproxy '*' …` for a direct
   connection and `curl -x http://127.0.0.1:<proxy-port> …` through the local
   proxy. Both return 200 → the endpoint is fine.
2. **Test the app's own path** in the emulator (§5). A real APK calling the
   real `globalFetch` / `fetchNative` / `requestChatData` succeeds in 1–2 s →
   the app is fine.
3. **Check whether DNS answers differently per resolver.** `nslookup` against
   several public resolvers, then `curl --resolve host:443:IP` for each
   result. A resolver inside China and one outside can return completely
   different addresses, and the foreign one is often unreachable from China.
4. **Compare with what the phone actually resolved** (§4.4).
5. **Check on the phone** (one minute): open `https://<endpoint>/v1/models` in
   the browser. A JSON error within a second means the network is fine (the
   401 is the point); an endless spinner means it is not.

**Do not assume the PC's result applies to the phone.** They are usually on
different subnets; a local proxy on the PC is not on the phone.

### 3.4 The embedding model fails to load: `Failed to fetch` in `transformers.web`

**Symptom**: an error dialog `TypeError: Failed to fetch` immediately after
sending a message, with a stack inside `assets/transformers.web-<hash>.js`
(`from_pretrained`). It happens while the prompt is being built — **the chat
request was never sent**.

**Mechanism** (`@huggingface/transformers` 3.8.1, `utils/hub.js`,
`getModelFile`): three steps, and the error you see is always the third one.

1. the cache (`tfCache`, a CacheStorage bucket keyed by the mirror URL),
2. `env.localModelPath` = `https://sv.risuai.xyz/transformers/<model>/…` —
   **exceptions are swallowed and a 404 continues**, so this step failing is
   invisible,
3. `env.remoteHost` = `https://huggingface.co/…` — unreachable from mainland
   China → `Failed to fetch`.

So the question is never "why did step 3 fail" but "why did step 2 not
succeed".

**How to read the stack**: the frame is in `PreTrainedModel.from_pretrained`'s
*else* branch (the encoder-only one) → a BERT-style model. In RisuAI only
`runEmbedding` reaches it: the embedding model used by long-term memory, extra
text and file attachments. The default is `db.hypaModel = 'MiniLM'` =
`Xenova/all-MiniLM-L6-v2`. Failing in `getModelJSON` means even `config.json`
/ `tokenizer.json` were missing; failing in `getModelFile` means only the ONNX
weights (~23 MB) were missing.

**Measured facts** (emulator, API 34, real APK, the app's own
`HypaProcesser.getEmbeds`):

* the model **does** run on Android: single-threaded wasm (the WebView is not
  cross-origin isolated, so no `SharedArrayBuffer`) plus SIMD. Cached, a cold
  start takes 1.68 s and 50 texts take 1.13 s. The problem was never the
  device.
* the first download shows **no progress at all**; at 107–585 KB/s, 23 MB
  takes 40 s to 3.5 minutes, and swiping the app away restarts it from zero.
* a `…GPU` embedding variant **errors out** in a WebView when no WebGPU
  adapter is available — it does not fall back to the CPU.

**Order of action**: (1) check the installed version — since `2026.10.298`
MiniLM is bundled and this problem is gone (only older builds have it);
(2) use `MiniLM` (not the GPU variants); (3) for an old build, let it download
once with network access to the mirror; (4) verify on the device through the
UI — *sidebar → Playground → Embedding → RUN*; (5) to reproduce the old
failure, clear the model cache and block the network (§5).

**Cloud embedding models ("custom")**: the request body is only `input` +
`model`, sent through `globalFetch` (plugin-http / reqwest, which does **not**
read the system proxy). Asymmetric models such as NVIDIA NIM's
`nvidia/nemotron-3.5-embed-1b` require `input_type`; since `2026.10.299`
`getEmbeds` adds it after the server asks for it and remembers the endpoint.
Note that NVIDIA's list contains five embedding models that are actually
retired — they answer `404 "Not found for account"`.

**Do not "just use a VPN"** — measured on a real device with a real bugreport:
with the proxy's TUN mode on, the app's socket really did enter the tunnel and
still failed. The same build, the same key and the same endpoint succeeded in
1.6 s on the emulator. The problem was that specific phone-to-endpoint path.

## 4. Reading an Android bugreport

A bugreport is a ~2 million line, ~180 MB text file. Do not read it linearly.

### 4.1 Locate the process

* Package `co.aiclient.risu`. In the `Package [co.aiclient.risu]` section, take
  the `appId` (the uid), `versionCode` / `versionName`, `lastUpdateTime` and
  `installerPackageName`. Check them against the build you think is installed.
* Find the pid in `dumpsys activity` or in the event log.

### 4.2 Cut the file before searching

`Select-String` over the whole file takes minutes. `grep -n` on Git Bash takes
10–20 s per keyword, which is enough. Locate the section headers first:

```
------ SYSTEM LOG (...)
------ EVENT LOG (...)
------ RADIO LOG (...)
------ MEMORY INFO
------ CPU INFO (...)
------ BLOCKED PROCESS WAIT-CHANNELS
------ VM TRACES JUST NOW
```

Search only inside `SYSTEM LOG`, filtered by **uid** (better than pid: the
WebView child processes have different pids but the same uid).

### 4.3 The signals

| Question | Search for |
|---|---|
| Did it crash? | `Historical Process Exit for uid=<uid>`, `am_kill : […,co.aiclient.risu`, `data/tombstones/` |
| Was it an ANR? | `Subject: Input dispatching timed out`, `VM TRACES AT LAST ANR`, `FS/data/anr/` |
| Who killed it? | `ApplicationExitInfo` → `reason` + `description` (table below) |
| Did the request go out? | the netd records (§4.4) |
| Was it really stuck? | `SSRU-CpuResourceTracker: … usages=<seconds>/120s>` |

**Process exit reasons** (`ApplicationExitInfo`, newest first; ignore the
`sandboxed_process0` entries of `com.google.android.webview:*` — those are the
aftermath of the host dying):

| reason | Meaning | Whose fault |
|---|---|---|
| `1 EXIT_SELF` | exited on its own | — |
| `2 SIGNALED` | killed by a signal (native crash) | **possibly ours** |
| `4 CRASH` | uncaught Java exception | **ours** |
| `5 CRASH_NATIVE` | native crash | **ours** |
| `6 ANR` | not responding | **ours** |
| `10 USER REQUESTED` | the user swiped it away (`description=…SwipeUpClean`) | the user |
| `13 OTHER KILLS BY SYSTEM` | cleaned up by the system | the system |
| `16 PACKAGE UPDATED` | a dependency was updated — typically Play updating WebView (`description=stop com.google.android.webview due to killDueToPackageUpdate`) | the system |

Cross-check with the system log (`ActivityManager: Killing <pid>:<pkg> … due
to …`), the event log (`am_kill : [user,pid,pkg,oom_adj,reason,…]`) and the
`Package [com.google.android.webview]` section's `lastUpdateTime` +
`installerPackageName=com.android.vending`. If all three agree on the same
second, that is the answer.

### 4.4 The netd DNS / connect records (the most useful section)

`dumpsys netd` → `trackDnsInfos` / `trackConnectInfos` give a **per-connection**
record (filter by `,uid:<uid>`):

```
2026-12-05 10:04:23.346 ,uid:10520 , hostname:a*e* , latencyMs:26 , eventType:1 , returnCode:0 , ipAddresses: {11*.7*.8*.22*, 240*.8c4*.1b0*.d0*.3c1*.5ec*.cea*.fff*};
2026-12-05 10:04:23.373 ,uid:10520 , ip:11*.7*.8*.22* , latencyMs:0 , error:115 , port:443 ;
```

**Hostnames and IPs are masked**, with two different rules:

* **Hostnames**: only the first and the last character survive — `a*e*` is
  `api.example.com`, `h*o` is `huggingface.co`.
* **IPs**: split on `.` / `:`, and **every segment keeps all but its last
  character, with the last character replaced by `*`**; a single-character
  segment becomes `*`, and an elided `::` segment becomes a single `*`. The
  port is *not* masked. Verified with known addresses: `127.0.0.1` →
  `12*.0*.0*.1*`, a Clash fake-IP `198.18.0.x` → `19*.1*.0*.1*`. So
  `11*.7*.8*.22*` is `11x.7x.8x.22x` — *not* `183.131.87.105` (that would be
  `18*.13*.87*.10*`). To confirm a guess, run the real address through this
  rule and compare.

Other details:

* `error:115` is `EINPROGRESS` — the normal return of a non-blocking connect,
  **not** an error.
* `198.18.x.x` is the Clash TUN fake-IP range: the connection went through a
  local proxy.
* `127.0.0.1:<proxy port>` means the connection **honoured the system proxy**
  (the WebView's own `fetch`). reqwest does not read the system proxy, so the
  app's API requests never appear there.
* **"a connect at time T, and then no further network activity for that uid"**
  is the hard evidence that the request went out and hung. That is what
  "no timeout" looks like.
* **Do not read causality into a time gap across processes.** If the process
  holding a connection was killed (§4.3), a connection in another process that
  happens to be 180 s later has nothing to do with it.

### 4.5 Red herrings

* `libperfctl: Can't open /proc/perfmgr/perf_ioctl` — one per frame, 120 per
  second on a 120 Hz screen. Normal log spam, not a loop.
* `auditd … avc: denied { search } … perfmgr` — permission noise, same reason.
* `FORTIFY: pthread_mutex_lock called on a destroyed mutex` plus
  `Chrome_InProcGp` SIGSEGV — the **WebView's own** GPU process crashing,
  unrelated to the port.
* `VM TRACES AT LAST ANR` may be days old — check the file's timestamp and the
  pid.
* No tombstone does not mean nothing happened, and a tombstone does not mean
  it happened today. Filter `FS/data/tombstones` and `FS/data/anr` by
  modification time.

## 5. No device? Probe the app from the emulator

The emulator answers "does the app's own request path work, and how long does
the timeout really take". It uses the computer's network, so it **cannot**
answer questions about the phone's network.

1. Build a **diagnostic** APK with the `devtools` feature
   (`android/build-apk.ps1 -Abi x86_64 -Devtools`). Release builds ship
   without WebView remote debugging on purpose — see `SECURITY.md`.
2. Install it, launch it, and dismiss the first-run screen. Until you do,
   `getDatabase()` is empty and the probes report `database is null`. UI
   Automator cannot see inside the WebView, so click by label over the CDP
   protocol.
3. Against a real endpoint, all three of `globalFetch`, `fetchNative` and
   `requestChatData` must succeed (reference: 1.4 s / 1.0 s / 2.1 s).
4. Against a black-hole endpoint (a TCP server that accepts and never writes),
   the non-streaming path fails after ≈180 s with
   `Request timed out after 180s …` and the server log shows **exactly one**
   accepted connection; the streaming path fails after ≈75 s with
   `No response from the server after 75 seconds …`. **More than one connection
   means the retry did not stop.**
5. When calling `requestChatData`, pass `tools: []` and `bias: {}` — the real
   flow always does.
6. Probes that both modify the database must not run in parallel (they
   overwrite each other's `aiModel` / `customModels`).
7. **Clear the app's data afterwards** (`adb shell pm clear co.aiclient.risu`) —
   the probes write API keys into the app's settings.

## 6. Un-minifying a stack trace

The error dialog of a release build points at
`assets/<chunk>-<hash>.js:<line>:<column>`. If the same chunk with the same
hash is in your `dist/assets/`, you can map it back to the source (V8 keeps
only the first 10 frames):

```js
// peek.mjs — print the code around a line/column
const lines = fs.readFileSync('dist/assets/<chunk>-<hash>.js', 'utf8').split('\n');
console.log(lines[line - 1].slice(col - 1 - 500, col - 1), '<<<HERE>>>', lines[line - 1].slice(col - 1, col - 1 + 400));
```

* The column is the **suspension point** of the async function, not the
  statement that failed. Function names may be reduced to a single letter —
  identify them by the neighbouring property names and string literals.
* Do not slice Chinese text with `cut -c` (it garbles the output); use node.
* Third-party packages are renamed, but `node_modules/<package>/src/*.js`
  keeps its structure — match by the *shape* of the call chain.
* The first line of the dialog, `Risu version`, reads `version.json` — it is
  **not** the installed version. Use the app's *Settings → App info* for that.

## 7. Collecting logs on a device

```bash
adb logcat -c
# reproduce
adb logcat -d > logcat.txt
```

Rust `println!` does not reach logcat unless the `RustStdoutStderr` plugin is
wired up, and the JS `console.log` needs the WebView's `INFO:CONSOLE` level
(`adb shell setprop log.tag.WebView VERBOSE`). Adding logging and
reproducing is therefore expensive on Android — **prefer drawing conclusions
from the state facts in a bugreport**.
