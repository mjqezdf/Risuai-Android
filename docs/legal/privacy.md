# Privacy Policy

**Last updated: 2026-12-10** — applies to the Android build of RisuAI published
from <https://github.com/mjqezdf/Risuai-Android> (application id
`co.aiclient.risu`).

## The short version

There is no account, no sign-up and no server run by this project. Everything
you type, every character you import and every API key you enter stays on your
device — until you point the app at a service, at which point that data goes to
the service **you** chose and to nobody else.

## What the app keeps on your device

| Data | Where it lives |
|---|---|
| Characters, chat history, lorebooks, prompts, themes | the app's private storage (`/data/data/co.aiclient.risu`) |
| API keys and endpoint configuration | the same place, in the app's settings database |
| Plugin storage | the same place |
| Bundled embedding model, downloaded models | the app's private storage |

This data is **not encrypted at rest**: it is protected by Android's app
sandbox, not by a password. Anyone with root access to the device, or with a
device backup that includes the app, can read it. Uninstalling the app deletes
it; if you have Android's backup service enabled, a copy may exist in your
Google account, under Google's terms.

The only Android permission the app requests is **`INTERNET`**. It has no
access to your location, camera, microphone, contacts, calendar, or to files
outside the ones you pick yourself in the system file picker. Files you import
or export go through Android's document picker, which means the system decides
what the app may see.

## What leaves your device, and when

The app is a client. It sends data out only in the situations below.

| Destination | When | What is sent |
|---|---|---|
| The model endpoint you configured | every message you send, and whenever the app builds a request | your prompt, the conversation context the app assembled, and any attachment you included |
| `huggingface.co`, `sv.risuai.xyz` | when a feature needs an embedding or tokenizer model that is not already on the device | the model file name |
| `risuai.net` and whatever host a character card references | when you import, update or render a character | the request itself, plus your IP address as with any HTTP request |
| Third-party services you switch on — translators, text-to-speech, image generation, web search | only while you use those features | the text, image or query you send them |
| A plugin you installed | when the plugin decides to | whatever the plugin sends; plugins are third-party code |

None of this passes through this project. There is no proxy, no relay and no
collector: the app talks to the endpoint it was configured with, directly.

Requests to third parties necessarily reveal your IP address to them, exactly
as a browser would. What those providers do with your data is governed by their
own privacy policies, not this one.

## No telemetry

The app ships no analytics SDK, no crash reporter, no advertising identifier
and no update beacon. It does not measure how you use it and does not report
that anywhere. The only automatic network activity is what a feature you
invoked requires — for example fetching a model the first time long-term memory
runs.

## Your choices

* **Which provider sees your conversations** is decided entirely by the API
  base URL and key you enter in the app's settings. Point it at a local model
  (Ollama, llama.cpp, …) and nothing about your chats leaves your network.
* **Plugins** are third-party code. Do not install one whose author you do not
  trust; a plugin runs inside the app and can reach the network.
* **Removing data** is done by uninstalling the app, or by clearing its storage
  in Android's app settings. There is no remote copy to delete, because there
  is no server.

## Children

The app is a general-purpose chat client and is not directed at children. It is
not designed to comply with COPPA, GDPR-K or equivalent regimes for children's
data, and should not be given to a child without an adult deciding what
endpoints it is allowed to talk to.

## Changes

This policy changes when the app's behaviour changes. The date at the top is
the last edit; the document's history is in this repository.

## Contact

Open an issue at <https://github.com/mjqezdf/Risuai-Android/issues>. For
anything you would rather not post publicly, use the private reporting channel
described in [SECURITY.md](https://github.com/mjqezdf/Risuai-Android/blob/main/SECURITY.md).