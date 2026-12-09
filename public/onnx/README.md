# Bundled ONNX Runtime Web backend

These files are the ONNX Runtime **Web** WASM backend, shipped inside the app so
that the embedding / translation models work without downloading a runtime from
a CDN. `src/ts/process/transformers.ts` selects them with:

```ts
env.backends.onnx.wasm.wasmPaths = '/onnx/'
```

Without it, ONNX Runtime Web defaults to `cdn.jsdelivr.net`, which is not
reachable from every network (notably from mainland China), and the model load
fails with a bare `TypeError: Failed to fetch`.

## Source

| | |
|---|---|
| Project | [microsoft/onnxruntime](https://github.com/microsoft/onnxruntime), package `onnxruntime-web` |
| Version | `1.22.0-dev.20250409-89f8206ba4` |
| Commit | `89f8206ba4` (2025-04-09) |
| Pulled in by | `@huggingface/transformers` 3.8.1 → `onnxruntime-web` |
| License | MIT — see [`LICENSE`](LICENSE) |

Both files below are **byte-identical** to the ones in the
`onnxruntime-web@1.22.0-dev.20250409-89f8206ba4` npm package:

| file | bytes | SHA-256 |
|---|---|---|
| `ort-wasm-simd-threaded.jsep.mjs` | 44,484 | `08fb86ec433c78bfb032c5d84a68b8e8e5a8d81268fa39e24314179a5767a5b9` |
| `ort-wasm-simd-threaded.jsep.wasm` | 21,596,019 | `c46655e8a94afc45338d4cb2b840475f88e5012d524509916e505079c00bfa39` |

To verify against your own install:

```bash
npm pack onnxruntime-web@1.22.0-dev.20250409-89f8206ba4
tar -xzf onnxruntime-web-*.tgz
sha256sum package/dist/ort-wasm-simd-threaded.jsep.{mjs,wasm}
```

## Updating

1. Bump `@huggingface/transformers` in `package.json` and run `pnpm install`.
2. Copy the two `ort-wasm-simd-threaded.jsep.*` files from the new
   `onnxruntime-web` package into this directory.
3. Refresh the hash table above and the version in this file.
4. Test with the app's own embedding path — the playground
   (*sidebar → Playground → Embedding → RUN*) must produce scores with the
   Hugging Face mirror and `huggingface.co` blocked. See
   [../../docs/TROUBLESHOOTING.md](../../docs/TROUBLESHOOTING.md).

## Notes

* The WASM backend is built with the **SIMD + threads** configuration
  (`simd-threaded`), but the WebView is not cross-origin isolated and therefore
  has no `SharedArrayBuffer`. transformers.js falls back to a single-threaded
  run; the files still work, just slower.
* Do **not** pick a `…GPU` embedding variant in the app: when the WebView
  cannot provide a WebGPU adapter, ONNX Runtime errors out instead of falling
  back to the wasm backend.
