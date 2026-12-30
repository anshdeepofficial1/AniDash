import { DurableObject } from 'cloudflare:workers';
import type { Env } from './types';

// Preserve the live SQLite-backed Durable Object's class, tables and shard names.
export class AniDashGuard extends DurableObject<Env> {
  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    ctx.storage.sql.exec('CREATE TABLE IF NOT EXISTS tickets (id TEXT PRIMARY KEY, binding TEXT NOT NULL, until_ms INTEGER NOT NULL, payload TEXT NOT NULL)');
    ctx.storage.sql.exec('CREATE INDEX IF NOT EXISTS ticket_expiry ON tickets(until_ms)');
    ctx.storage.sql.exec('CREATE TABLE IF NOT EXISTS counters (id TEXT PRIMARY KEY, until_ms INTEGER NOT NULL, hits INTEGER NOT NULL)');
    ctx.storage.sql.exec('CREATE INDEX IF NOT EXISTS counter_expiry ON counters(until_ms)');
  }
  private checkKey(key: string) {
    if (!/^[a-f0-9]{64}$/.test(key)) throw new Error('Expected SHA-256 digest');
  }
  private async scheduleCleanup() {
    if (await this.ctx.storage.getAlarm() === null) await this.ctx.storage.setAlarm(Date.now() + 300_000);
  }
  // Keep the prior RPC interface during rolling upgrades and rollback.
  async putTicket(id: string, binding: string, payload: string, ttl: number) {
    this.checkKey(id); this.checkKey(binding);
    if (!Number.isSafeInteger(ttl) || ttl < 1000 || ttl > 600_000 ||
        typeof payload !== 'string' || new TextEncoder().encode(payload).length > 16384) throw new Error('Invalid ticket');
    const value: unknown = JSON.parse(payload);
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('Invalid ticket payload');
    this.ctx.storage.sql.exec('INSERT INTO tickets(id,binding,until_ms,payload) VALUES(?,?,?,?)', id, binding, Date.now()+ttl, payload);
    await this.scheduleCleanup();
  }
  async takeTicket(id: string, binding: string) {
    this.checkKey(id); this.checkKey(binding);
    const row = this.ctx.storage.sql.exec('DELETE FROM tickets WHERE id=? AND binding=? AND until_ms>? RETURNING payload', id, binding, Date.now()).toArray()[0];
    return row ? String(row.payload) : null;
  }
  async checkRate(id: string, max: number, windowMs: number) {
    this.checkKey(id);
    if (!Number.isSafeInteger(max) || max < 1 || !Number.isSafeInteger(windowMs) || windowMs < 1000 || windowMs > 86_400_000) throw new Error('Invalid rate policy');
    const now = Date.now();
    const rows = this.ctx.storage.sql.exec(`INSERT INTO counters(id,until_ms,hits) VALUES (?,?,1)
      ON CONFLICT(id) DO UPDATE SET
        hits=CASE WHEN counters.until_ms<=? THEN 1 ELSE counters.hits+1 END,
        until_ms=CASE WHEN counters.until_ms<=? THEN excluded.until_ms ELSE counters.until_ms END
      WHERE counters.until_ms<=? OR counters.hits<?
      RETURNING hits`, id, now+windowMs, now, now, now, max).toArray();
    await this.scheduleCleanup();
    if (rows.length) return { allowed: true, retryAfter: 0 };
    const row = this.ctx.storage.sql.exec('SELECT until_ms FROM counters WHERE id=?', id).toArray()[0];
    if (!row) throw new Error('Counter unavailable');
    return { allowed: false, retryAfter: Math.max(1, Math.ceil((Number(row.until_ms)-now)/1000)) };
  }
  override async alarm() {
    const now = Date.now();
    this.ctx.storage.sql.exec('DELETE FROM tickets WHERE until_ms<=?', now);
    this.ctx.storage.sql.exec('DELETE FROM counters WHERE until_ms<=?', now);
    if (this.ctx.storage.sql.exec('SELECT 1 AS present FROM tickets UNION ALL SELECT 1 FROM counters LIMIT 1').toArray().length) {
      await this.ctx.storage.setAlarm(now + 300_000);
    }
  }
}
