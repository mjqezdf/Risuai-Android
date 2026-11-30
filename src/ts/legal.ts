// Legal document URLs for this distribution.
//
// Upstream RisuAI links to the original authors' pages (account.sionyw.com).
// A fork that ships builds to third parties MUST:
//   1. host its own Terms of Service and Privacy Policy pages,
//   2. point the two constants below at those pages,
//   3. keep the ToS/Privacy prompt in front of service usage (login / API calls),
//   4. only then set VITE_RISU_LEGAL_CONFIGURED=TRUE.
// See src/lib/Others/Legal.svelte for the upstream notice; flipping that flag
// without real pages behind it is not compliant.
//
// You can also override at build time without editing this file:
//   VITE_RISU_TERMS_URL / VITE_RISU_PRIVACY_URL

export const LEGAL_TERMS_URL: string =
    import.meta.env.VITE_RISU_TERMS_URL || 'https://account.sionyw.com/terms'

export const LEGAL_PRIVACY_URL: string =
    import.meta.env.VITE_RISU_PRIVACY_URL || 'https://account.sionyw.com/privacy'
