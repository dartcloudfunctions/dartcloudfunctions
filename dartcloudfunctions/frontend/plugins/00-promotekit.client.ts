import { defineNuxtPlugin } from 'nuxt/app';
import { getReferral, isReferralId } from '~/utils/useReferral';

const REF_COOKIE = 'promotekit_referral';
const PK_URL = 'https://cdn.promotekit.com/promotekit.js';
const PK_KEY = '1393ceb4-d9f7-4a16-8f24-4b14d32ca716';

export default defineNuxtPlugin(() => {
  if (!process.client) return;

  // Retire the unbounded cache. Only the vendor may create/renew attribution.
  try { localStorage.removeItem(REF_COOKIE); } catch {}
  const existingReferral = getReferral();
  for (const pair of document.cookie.split(';')) {
    if (existingReferral) break;
    const [name, ...parts] = pair.trim().split('=');
    if (name !== REF_COOKIE) continue;
    let value = parts.join('=');
    try { value = decodeURIComponent(value); } catch {}
    if (isReferralId(value)) continue;
    const expired = `${REF_COOKIE}=; Max-Age=0; path=/`;
    document.cookie = expired;
    // Older releases wrote both host-only and parent-domain short codes.
    const labels = location.hostname.split('.');
    for (let i = 0; i < labels.length - 1; i++) {
      document.cookie = `${expired}; domain=${labels.slice(i).join('.')}`;
    }
  }

  // Keep the original query available until PromoteKit resolves its short code.
  // Legacy app links used pk/pk_ref; map those to the vendor's supported ref.
  const url = new URL(location.href);
  if (!['ref', 'aff', 'promocode', 'via'].some(key => url.searchParams.has(key))) {
    const legacy = url.searchParams.get('pk') || url.searchParams.get('pk_ref');
    if (legacy) {
      url.searchParams.set('ref', legacy);
      history.replaceState(history.state, '', url.toString());
    }
  }
  if (document.querySelector(`script[src="${PK_URL}"]`)) return;
  const script = document.createElement('script');
  script.src = PK_URL;
  script.async = true;
  script.setAttribute('data-promotekit', PK_KEY);
  document.head.appendChild(script);
});
