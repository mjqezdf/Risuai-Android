# Xenova/all-MiniLM-L6-v2 (bundled)

The embedding model RisuAI's long-term memory uses by default (`db.hypaModel = 'MiniLM'`), shipped
inside the APK so that a chat with memory on never has to download it first.
`initTransformers()` in `src/ts/process/transformers.ts` answers the mirror URLs from these files
through `env.customCache.match`, which transformers.js treats as a cache hit.

- Source: https://huggingface.co/Xenova/all-MiniLM-L6-v2 at revision
  `751bff37182d3f1213fa05d7196b954e230abad9` — the ONNX conversion of
  https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2
- License: Apache-2.0, see `LICENSE`. Both model cards declare `license: apache-2.0`.
- Only what the wasm device asks for with `dtype: "q8"` is kept. Other dtypes (`model.onnx`, used by
  the `webgpu` device) and every other embedding model are not bundled and still download.

| file | bytes | SHA-256 |
|---|---|---|
| `config.json` | 675 | `6096f8c9a6d9fe1d5dcb5cdd0d4721fd1a0b32781039a1c291d0eb6a4da4a55f` |
| `tokenizer.json` | 742,346 | `754fbace50a65eb13073189fde35f561d96d630920b6a65bbf8dbadf9a4896c3` |
| `tokenizer_config.json` | 381 | `ac4db152b467998d8ded6c68803f885b964945df9dda3d58fea1f5d4cb55b882` |
| `onnx/model_quantized.onnx` | 22,972,370 | `afdb6f1a0e45b715d0bb9b11772f032c399babd23bfc31fed1c170afc848bdb1` |

To update: replace the files, refresh this table, and keep `bundledModelFiles` in `transformers.ts`
in sync.
