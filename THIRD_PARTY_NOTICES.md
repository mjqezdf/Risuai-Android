# Third-party notices

This project is GPL-3.0 (see [LICENSE](LICENSE)). It also ships or depends on
the third-party components listed below. The upstream RisuAI project, from which
the majority of the source code originates, has its own dependency tree — this
page covers the components that **this fork** adds or pins, and the ones that
are redistributed as binaries inside the repository.

## Redistributed binaries

These files are committed to the repository and end up inside the built
application (and therefore inside the APK).

### ONNX Runtime Web — MIT

* Files: `public/onnx/ort-wasm-simd-threaded.jsep.mjs`,
  `public/onnx/ort-wasm-simd-threaded.jsep.wasm`
* Version: `1.22.0-dev.20250409-89f8206ba4` (commit `89f8206ba4`)
* Copyright (c) Microsoft Corporation
* License text: [`public/onnx/LICENSE`](public/onnx/LICENSE)
* Details and hashes: [`public/onnx/README.md`](public/onnx/README.md)

### Xenova/all-MiniLM-L6-v2 — Apache-2.0

* Files: `public/models/Xenova/all-MiniLM-L6-v2/`
* Source: <https://huggingface.co/Xenova/all-MiniLM-L6-v2> at revision
  `751bff37182d3f1213fa05d7196b954e230abad9`, the ONNX conversion of
  <https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2>
* Copyright the respective authors of the model and of the sentence-transformers
  project
* License text: [`public/models/Xenova/all-MiniLM-L6-v2/LICENSE`](public/models/Xenova/all-MiniLM-L6-v2/LICENSE)
* Details and hashes: [`public/models/Xenova/all-MiniLM-L6-v2/README.md`](public/models/Xenova/all-MiniLM-L6-v2/README.md)

Only the `q8` weights that the wasm backend asks for are bundled. Other
dtypes and all other embedding models are downloaded at runtime.

## Runtime dependencies added by this fork

| Package | Version | License | Why |
|---|---|---|---|
| `tauri-plugin-opener` (Rust + npm) | 2.7.3 | MIT / Apache-2.0 | replaces `tauri-plugin-shell`, which is desktop-only and does not build for Android |
| `tauri-plugin-http` (Rust) | 2.9.0 | MIT / Apache-2.0 | version-paired with `@tauri-apps/plugin-http` 2.9.0 — the IPC protocol changed across releases |
| `reqwest` with `rustls-tls` | 0.11.16 | MIT / Apache-2.0 | `openssl-sys` cannot be cross-compiled for Android |
| `oauth2` with `rustls-tls` | 5.0.0 | MIT | same reason |

The full dependency list of the application is in `package.json`,
`pnpm-lock.yaml` and `src-tauri/Cargo.lock`.

## Services the application talks to

The application is a client. Depending on the features you use, it contacts
third-party hosts. None of them are operated by this project, and each has its
own privacy policy:

| Host | Used for |
|---|---|
| the model API endpoint you configured | your prompts and the model's replies |
| `huggingface.co` | downloading embedding models that are not bundled |
| `sv.risuai.xyz` | mirror for the same model downloads |
| `cdn.jsdelivr.net` | not used any more for the ONNX runtime (bundled instead) |
| `risuai.net`, character/media hosts | character cards, images, realm assets |

See [docs/LEGAL.md](docs/LEGAL.md) for what a distributor of this app has to
disclose.

## Attribution

The application, and the overwhelming majority of its source code, originates
from **RisuAI** — <https://github.com/kwaroran/Risuai> — Copyright its
respective authors, GPL-3.0. This repository is a fork that adds an Android
port; see [docs/UPSTREAM-SYNC.md](docs/UPSTREAM-SYNC.md) for what was changed
and why.
