# AniDash website — Hayase-derived SvelteKit source

This website is adapted from https://github.com/hayase-app/website (upstream revision 35ce13272e9eb1aa9c87da13333738faf72d7d3b).
The upstream Business Source License 1.1 is retained in LICENSE and served at /hayase-license.txt. The AniDash owner indicated they have production-use permission.
This license applies to the derived website source; it does not change the license of the rest of AniDash.
The upstream implementation is retained in the source and the upstream-reference directory; original service integrations and branded content are not included in the production build.
The marketing homepage uses SvelteKit with a read-only AniDash Go iframe. Existing AniDash content routes, release integration and verification deep link are preserved from the parent website.
 
Build from the website directory:
  npm --prefix hayase ci --legacy-peer-deps --ignore-scripts --no-audit --no-fund
  npm --prefix hayase run build:site

Public output: hayase/build. The build copies existing AniDash assets and static routes. Vercel's existing API rewrites remain active.
