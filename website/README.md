# AniDash official website

The marketing homepage is built from the adapted Hayase SvelteKit website in `hayase/`. Existing native/download, release, legal and verification pages remain here and are included in the built output. The API share-page routes are retained.
 
Run `npm --prefix hayase ci --legacy-peer-deps --ignore-scripts --no-audit --no-fund`, then `npm --prefix hayase run build:site`. Vercel uses `hayase/build` as the static output.

See `hayase/README.md` and `hayase/LICENSE` for source provenance and licensing.
