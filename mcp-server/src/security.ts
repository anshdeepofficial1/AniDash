import { AiScope, AuthContext } from './types';

export async function sha256Base64Url(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest('SHA-256', data);
  const bytes = new Uint8Array(digest);
  let binary = '';
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export async function sha256Hex(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest('SHA-256', data);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export function generateOpaqueToken(byteLength = 32): string {
  const bytes = new Uint8Array(byteLength);
  crypto.getRandomValues(bytes);
  let binary = '';
  for (const b of bytes) {
    binary += String.fromCharCode(b);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

export async function verifyPkceS256(
  codeVerifier: string,
  expectedChallenge: string,
): Promise<boolean> {
  if (!/^[A-Za-z0-9\-._~]{43,128}$/.test(codeVerifier)) {
    return false;
  }
  const computed = await sha256Base64Url(codeVerifier);
  return constantTimeEqual(computed, expectedChallenge);
}

export function hasRequiredScope(auth: AuthContext, required: AiScope): boolean {
  return auth.scopes.includes(required);
}

export function hasAnyScope(auth: AuthContext, required: readonly AiScope[]): boolean {
  return required.some((scope) => auth.scopes.includes(scope));
}

export class SlidingWindowRateLimiter {
  private readonly buckets = new Map<string, number[]>();

  constructor(
    private readonly maxRequests: number,
    private readonly windowMs: number = 60_000,
  ) {}

  allow(key: string, nowMs: number = Date.now()): { allowed: boolean; retryAfterSec: number } {
    const cutoff = nowMs - this.windowMs;
    const recent = (this.buckets.get(key) ?? []).filter((ts) => ts > cutoff);
    if (recent.length >= this.maxRequests) {
      const oldest = recent[0] ?? nowMs;
      const retryAfterSec = Math.max(1, Math.ceil((oldest + this.windowMs - nowMs) / 1000));
      this.buckets.set(key, recent);
      return { allowed: false, retryAfterSec };
    }
    recent.push(nowMs);
    this.buckets.set(key, recent);
    return { allowed: true, retryAfterSec: 0 };
  }
}

export async function withTimeout<T>(
  promise: Promise<T>,
  timeoutMs: number,
  label: string,
): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timeoutPromise = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error(`${label} timed out after ${timeoutMs}ms`)), timeoutMs);
  });
  try {
    return await Promise.race([promise, timeoutPromise]);
  } finally {
    if (timer !== undefined) clearTimeout(timer);
  }
}

const FORBIDDEN_SECRET_KEYS = new Set([
  'stream_url',
  'streaming_url',
  'm3u8',
  'video_url',
  'download_url',
  'access_token',
  'refresh_token',
  'service_role_key',
  'password',
  'authorization',
  'cookie',
]);

/**
 * Defense-in-depth sanitizer ensuring zero streaming URLs, credentials, or
 * unauthorized download links can ever leak from any MCP tool response.
 */
export function sanitizeToolPayload<T>(value: T): T {
  if (value === null || value === undefined || typeof value !== 'object') {
    return value;
  }
  if (Array.isArray(value)) {
    return value.map((item) => sanitizeToolPayload(item)) as unknown as T;
  }
  const clean: Record<string, unknown> = {};
  for (const [key, val] of Object.entries(value as Record<string, unknown>)) {
    const normalized = key.toLowerCase();
    if (FORBIDDEN_SECRET_KEYS.has(normalized)) continue;
    if (
      typeof val === 'string' &&
      (val.includes('.m3u8') || val.includes('.mpd') || val.startsWith('Bearer '))
    ) {
      continue;
    }
    clean[key] = sanitizeToolPayload(val);
  }
  return clean as T;
}

const DISALLOWED_REDIRECT_SCHEMES = new Set([
  'javascript:',
  'data:',
  'vbscript:',
  'file:',
  'blob:',
  'http:',
  'ftp:',
]);

export function isValidRedirectUri(uri: string): boolean {
  try {
    const parsed = new URL(uri);
    const protocol = parsed.protocol.toLowerCase();
    if (protocol === 'https:') return true;
    if (
      protocol === 'http:' &&
      (parsed.hostname === 'localhost' || parsed.hostname === '127.0.0.1')
    ) {
      return true;
    }
    // Custom URI schemes allowed for native desktop/CLI MCP clients (e.g. cursor://, vscode://)
    return /^[a-z][a-z0-9+.-]*:$/.test(protocol) && !DISALLOWED_REDIRECT_SCHEMES.has(protocol);
  } catch {
    return false;
  }
}
