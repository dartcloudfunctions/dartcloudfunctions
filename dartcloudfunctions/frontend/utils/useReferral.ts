// utils/useReferral.ts
import { useCookie } from 'nuxt/app';

export const REF_COOKIE  = 'promotekit_referral';
export const UUID_COOKIE = 'promotekit_referral_uuid';

/**
 * Ensure there's a UUID stored in cookies (and mirror to localStorage).
 * Returns the UUID string on client, or null during SSR if not yet set.
 */
export function ensureUuid(): string | null {
  const uuidCookie = useCookie<string | null>(UUID_COOKIE, {
    path: '/', sameSite: 'lax', maxAge: 60 * 60 * 24 * 365,
  });

  if (uuidCookie.value?.trim()) return uuidCookie.value;
  if (!process.client) return null;

  const newUuid = globalThis.crypto?.randomUUID?.() ?? v4polyfill();
  uuidCookie.value = newUuid;
  try { localStorage.setItem(UUID_COOKIE, newUuid); } catch {}
  return newUuid;
}

/** Validate the provider's referral identifier, never an affiliate short code. */
export function isReferralId(value: unknown): value is string {
  return typeof value === 'string' &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
}

/** Read the live vendor cookie without extending its attribution window. */
export function getReferral(): string | undefined {
  if (!process.client) return undefined;
  for (const pair of document.cookie.split(';')) {
    const [name, ...parts] = pair.trim().split('=');
    if (name !== REF_COOKIE) continue;
    try {
      const value = decodeURIComponent(parts.join('='));
      if (isReferralId(value)) return value;
    } catch {}
  }
  return undefined;
}

/** Allow an in-flight vendor lookup to finish without blocking ordinary checkout. */
export async function waitForReferral(): Promise<string | undefined> {
  if (!process.client) return undefined;
  const query = new URLSearchParams(location.search);
  if (!['ref', 'aff', 'promocode', 'via', 'pk', 'pk_ref'].some(key => query.has(key))) {
    return getReferral();
  }
  for (let attempt = 0; attempt < 20; attempt++) {
    const referral = getReferral();
    if (referral) return referral;
    await new Promise(resolve => setTimeout(resolve, 100));
  }
  return getReferral();
}

// ---------- helpers ----------
function v4polyfill(): string {
  const rnds = getRandomBytes(16);
  const r6 = rnds[6] ?? 0;
  const r8 = rnds[8] ?? 0;
  rnds[6] = (r6 & 0x0f) | 0x40; // version 4
  rnds[8] = (r8 & 0x3f) | 0x80; // variant
  const hex = Array.from(rnds, (b) => b.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

function getRandomBytes(n: number): Uint8Array {
  const arr = new Uint8Array(n);
  if (typeof globalThis !== 'undefined' && globalThis.crypto?.getRandomValues) {
    return globalThis.crypto.getRandomValues(arr);
  }
  for (let i = 0; i < n; i++) arr[i] = Math.floor(Math.random() * 256);
  return arr;
}