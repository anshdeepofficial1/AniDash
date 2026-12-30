# AniDash AI Connect v2

Cloudflare Worker remote MCP. The production issuer/resource remains the existing workers.dev endpoint, not the Vercel website. Configure Supabase URL and publishable/anon key plus the server-only service-role key and OAuth signing secret in the Worker environment. Never commit credentials.

## Deploy safely

1. Run `npm ci`, `npm run typecheck`, `npm test` and `npx wrangler deploy --dry-run`.
2. Verify the existing production Worker bindings and secrets (including any Durable Object binding) and back up the Supabase project. Ensure the two December 27 migrations are already applied; do not rerun them on production.
3. Apply the reviewed v2 migration before changing the Worker, and test RLS and the transactional RPC on staging. Confirm the existing issuer / OAuth metadata URLs remain unchanged.
4. Deploy only after the existing Durable Object migration history is confirmed (the class, binding and shard schema are preserved). Verify unauthenticated health and OAuth metadata; reconnect a test user, sync, and verify read scopes, then separately opt in to writes. Never test writes on a user's real watch history without their explicit approval.
5. Existing OAuth clients may need reauthorization for newly introduced write scopes.

## Import workflow

Preview resolves known titles and returns exact `apply_items`, a short-lived `preview_key`, and `apply_idempotency_key`. Ambiguous titles must be re-previewed after a user selects a canonical ID. Apply only the reviewed items (or an unchanged subset); never invent episode counts or watched dates. The import requires read watchlist and write watchlist, history, and progress scopes. The database RPC uses a transaction and locks the per-user batch key to stop concurrent replays. If no watched date is available, the watchlist episode count is imported without creating a fictional dated history or progress event.

Prioritize staging DB tests and production smoke tests before submission.
