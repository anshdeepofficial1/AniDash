# AniDash Expressive website

Independent redesign of the official AniDash download website (anidashweb.vercel.app), not AniDash Go.

- All original website pages, assets, API handlers, clean URL rewrites and Android assetlinks remain included.
- New expressive.css provides the shared visual system; the verification and standalone policy pages received matching colors. No policy wording or authentication logic was changed.
- Original AniDash screenshots are used. No Rhythm website source or assets were copied; its public Android repository is not its website source.
- Static checks: all original href/src references, IDs and scripts retained; local file links resolve; app.js and API JavaScript syntax checks pass.
- Live GitHub release fetching, sign-in redirects on a real device, external iframe, responsive rendering and Vercel function integrations require browser/preview testing. Local Chromium was unavailable.
- Existing verification page still forwards query/hash parameters to anidash://verified; no changes to its redirect script.
- The original privacy and terms documents remain drafts for review. Do not claim they have been finalized.
- The included MCP and SQL files are byte-for-byte unchanged from the supplied archive. No database migrations, backend deployments, GitHub pushes or website publication were performed.
- Local Vercel project-link cache (.vercel/) is omitted; use the existing Vercel project and environment variables when authorized.

## Local review

Serve the website directory using a static HTTP server with clean URL support, or use an authorized Vercel preview. Do not deploy to production until desktop/mobile rendering, downloads and account verification are checked.
