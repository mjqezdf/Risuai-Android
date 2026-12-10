# Legal requirements for distributing a build

Upstream RisuAI ships a notice in `src/lib/Others/Legal.svelte` that applies to
every fork and every self-hosted instance. It is reproduced here because it is
a condition of use, not a suggestion.

> If you are **not** running a "self-hosted instance for private use from the
> original repository", and **not** a "simple fork for testing and development to
> PR back to the original repository", you must:
>
> 1. create your own Terms of Service page and change the Terms of Service URL
>    in the source code to your own,
> 2. create your own Privacy Policy page and change the Privacy Policy URL in
>    the source code to your own,
> 3. keep the Terms of Service / Privacy Policy prompt in front of the parts
>    that use the service (login, API calls),
> 4. only then set `VITE_RISU_LEGAL_CONFIGURED=TRUE`.

If you are running a private, self-hosted instance for personal use, or you are
just forking to test and to send pull requests upstream, you may set
`VITE_RISU_LEGAL_CONFIGURED=TRUE` without any of the above.

## This fork's own documents

This repository does **not** fall into either exemption any more: it publishes
installable APKs, so it has its own pair of pages and the build points at them.

| Document | File | Published at |
|---|---|---|
| Terms of Service | [`docs/legal/terms.md`](legal/terms.md) | <https://mjqezdf.github.io/Risuai-Android/legal/terms.html> |
| Privacy Policy | [`docs/legal/privacy.md`](legal/privacy.md) | <https://mjqezdf.github.io/Risuai-Android/legal/privacy.html> |

They are served by GitHub Pages from this `docs/` directory, which is why the
URLs end in `.html` while the files end in `.md` — Pages renders the Markdown.
Both are written to describe what the code actually does; if you change where
the app sends data, change the privacy policy in the same commit.

A build made **without** `VITE_RISU_TERMS_URL` / `VITE_RISU_PRIVACY_URL` still
falls back to upstream's pages and must not be distributed.

## How this fork wires it up

| Piece | Where |
|---|---|
| The URLs the app opens | `src/ts/legal.ts` (`LEGAL_TERMS_URL`, `LEGAL_PRIVACY_URL`) |
| The in-app prompt | `src/lib/Others/Legal.svelte` (upstream) |
| The prompt's links | `src/lib/Others/AlertComp.svelte` |
| The gate | `VITE_RISU_LEGAL_CONFIGURED` in the build environment |

`src/ts/legal.ts` reads two build-time variables and falls back to **upstream's**
pages:

```ts
export const LEGAL_TERMS_URL: string =
    import.meta.env.VITE_RISU_TERMS_URL || 'https://account.sionyw.com/terms'
export const LEGAL_PRIVACY_URL: string =
    import.meta.env.VITE_RISU_PRIVACY_URL || 'https://account.sionyw.com/privacy'
```

That fallback is correct for a build that is clearly upstream's, but it is **not**
sufficient for a build that you distribute under your own name: the prompt
would point at somebody else's terms while claiming to be configured.

### The two correct configurations

**A. You distribute a build.** Host your own pages, then:

```ini
# .env.local (git-ignored) or the CI environment
VITE_RISU_TERMS_URL=https://your.host/terms
VITE_RISU_PRIVACY_URL=https://your.host/privacy
VITE_RISU_LEGAL_CONFIGURED=TRUE
```

The pages must be reachable **without** the app's API key and without a login.
This fork's own pair is in [`legal/terms.md`](legal/terms.md) and
[`legal/privacy.md`](legal/privacy.md) — copy it as a starting point, but it is
their published text, not legal advice for yours. Replace every `[BRACKETED]` placeholder and have the result reviewed
for your jurisdiction before publishing.

**B. You build for yourself, for testing, or to contribute upstream.** Leave
`VITE_RISU_LEGAL_CONFIGURED` unset (or `FALSE`). The app then shows upstream's
"legal documents not configured" notice, which explains the situation to
whoever opens it. If you prefer the notice gone for your own private use, set
it to `TRUE` — upstream explicitly allows that.

### The mistake to avoid

Do not set `VITE_RISU_LEGAL_CONFIGURED=TRUE` while the URLs still point at
`account.sionyw.com`. That combination tells the user "this distribution has
its own terms and privacy policy" while linking to upstream's — which is the
one thing upstream's notice asks you not to do.

## What your privacy policy has to describe

The application stores and sends the following. The one in
[`legal/privacy.md`](legal/privacy.md) covers it; adapt it to your build.

**Stored on the device only**

* chat history, characters, lorebooks, settings
* the API keys you configured (in the app's private storage)
* cached model files and assets

**Sent to third parties, depending on what you use**

* your prompts and the model's replies go to the API endpoint you configured
  (OpenAI, Anthropic, a compatible relay, a local server …) under that
  provider's terms
* character cards, images and realm assets are fetched from third-party asset
  hosts
* embedding models that are not bundled are downloaded from `huggingface.co` or
  its `sv.risuai.xyz` mirror

**Not collected by this project**

* no analytics, no telemetry, no crash reporting, no advertising
* no account system and no server-side database

## Licence obligations

The code is GPL-3.0. If you distribute a binary, you must:

* keep the licence and the copyright notices,
* make the corresponding source available — the natural way is to publish your
  fork's source, which is what this repository is for,
* state the changes you made (see [UPSTREAM-SYNC.md](UPSTREAM-SYNC.md)),
* keep the third-party notices intact
  ([THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)).

Bundling the GPL-3.0 application in an APK does not change any of that.
