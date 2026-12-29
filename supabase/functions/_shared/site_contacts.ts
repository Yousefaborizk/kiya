// Reads a company's own public pages for its email, phone and WhatsApp. Costs nothing.
import { dialCode } from './geo.ts';
import { domainOf } from './web_search.ts';

export interface SiteFacts {
  reached: boolean;
  email: string | null;
  phone: string | null;
  whatsapp: string | null;
  siteName: string | null;
  about: string | null;
}

const PAGE_TIMEOUT_MS = 6_000;
const MAX_PAGE_BYTES = 200_000;

/** Search results are not trusted: only ordinary public web addresses are opened. */
export function isPublicUrl(url: string): boolean {
  try {
    const u = new URL(url);
    return ['http:', 'https:'].includes(u.protocol) && !u.port && !u.username &&
      /\.[a-z][a-z0-9-]+$/i.test(u.hostname) && !/\.(local|internal|localhost|lan|home|arpa)$/i.test(u.hostname);
  } catch {
    return false;
  }
}

async function fetchPage(url: string): Promise<{ html: string; url: string } | null> {
  const signal = AbortSignal.timeout(PAGE_TIMEOUT_MS);
  try {
    for (let hop = 0; hop < 4; hop++) {
      if (!isPublicUrl(url)) return null;
      const res = await fetch(url, {
        redirect: 'manual',
        headers: { 'User-Agent': 'Mozilla/5.0 (compatible; LeadResearch/1.0)', Accept: 'text/html' },
        signal,
      });
      const next = res.headers.get('location');
      if (res.status >= 300 && res.status < 400 && next) {
        await res.body?.cancel();
        url = new URL(next, url).href;
        continue;
      }
      if (!res.ok || !res.body || !(res.headers.get('content-type') ?? '').includes('html')) {
        await res.body?.cancel();
        return null;
      }
      const decoder = new TextDecoder();
      let html = '';
      let bytes = 0;
      const reader = res.body.getReader();
      while (bytes < MAX_PAGE_BYTES) {
        const { done, value } = await reader.read();
        if (done) break;
        bytes += value.length;
        html += decoder.decode(value, { stream: true });
      }
      await reader.cancel();
      return { html, url };
    }
  } catch {
    // A slow or broken site is normal; the lead simply has no contacts.
  }
  return null;
}

function decodeEntities(s: string): string {
  return s
    .replace(/&#(\d{1,6});/g, (_, n) => String.fromCodePoint(Math.min(Number(n), 0x10ffff)))
    .replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#x27;|&apos;/gi, "'")
    .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&nbsp;/g, ' ');
}

function meta(html: string, name: string): string | null {
  for (const [tag] of html.slice(0, 60_000).matchAll(/<meta\s[^>]{1,800}>/gi)) {
    if (!new RegExp(`(?:name|property)=["']${name}["']`, 'i').test(tag)) continue;
    const content = tag.match(/content="([^"]*)"/i)?.[1] ?? tag.match(/content='([^']*)'/i)?.[1];
    const text = decodeEntities(content ?? '').replace(/\s+/g, ' ').trim();
    if (text) return text;
  }
  return null;
}

const NOT_EMAILS = /\.(png|jpe?g|gif|webp|svg|css|js)$|@(example|domain|email|sentry|wixpress|yourdomain|yoursite)\.|@\dx|sentry/i;

export function pickEmail(html: string, siteDomain: string | null): string | null {
  const text = decodeEntities(html).replace(/%40/g, '@');
  const found = new Set<string>();
  for (const m of text.matchAll(/\b[a-z0-9][a-z0-9._+-]{0,40}@[a-z0-9-]{1,50}(?:\.[a-z0-9-]{2,30}){1,3}\b/gi)) {
    const email = m[0].toLowerCase();
    if (!NOT_EMAILS.test(email)) found.add(email);
    if (found.size > 30) break;
  }
  const rank = (e: string) =>
    (siteDomain && e.endsWith(`@${siteDomain}`) ? 0 : 4) +
    (/^(sales|purchas|procure|import|commercial|marketing)/.test(e) ? 0 : /^(info|contact|hello|office)/.test(e) ? 1 : 2);
  return [...found].sort((a, b) => rank(a) - rank(b))[0] ?? null;
}

/** "+" and digits when the country is known or written, otherwise null. */
export function toInternational(raw: string, country: string | null): string | null {
  let s = raw.replace(/%20/g, '').replace(/[^\d+]/g, '');
  if (s.startsWith('00')) s = `+${s.slice(2)}`;
  if (!s.startsWith('+')) {
    const dial = dialCode(country);
    if (!dial) return null;
    if (s.startsWith('0')) s = `+${dial}${s.slice(1)}`;
    else if (s.startsWith(dial) && s.length > dial.length + 7) s = `+${s}`;
    else if (s.length >= 8 && s.length <= 10) s = `+${dial}${s}`;
    else return null;
  }
  return /^\+[1-9]\d{7,14}$/.test(s) ? s : null;
}

export function pickPhones(html: string, country: string | null): { phone: string | null; whatsapp: string | null } {
  let whatsapp: string | null = null;
  for (const m of html.matchAll(/(?:wa\.me\/|whatsapp\.com\/send\/?\?(?:[^"'\s]{0,80}?&(?:amp;)?)?phone=)(?:%2B|\+)?(\d{8,15})/gi)) {
    whatsapp = toInternational(`+${m[1]}`, country);
    if (whatsapp) break;
  }
  let phone: string | null = null;
  for (const m of html.matchAll(/href=["']tel:([^"']{6,30})["']/gi)) {
    phone = toInternational(m[1], country);
    if (phone) break;
  }
  if (!phone) {
    const text = html.replace(/<[^>]{1,2000}>/g, ' ');
    for (const m of text.matchAll(/(?:\+|\b00)\d[\d\s().-]{7,17}\d/g)) {
      phone = toInternational(m[0], country);
      if (phone) break;
    }
  }
  return { phone, whatsapp };
}

function contactLink(html: string, base: string): string | null {
  for (const m of html.matchAll(/<a\s[^>]{0,500}?href=["']([^"'#]{1,300})["'][^>]{0,300}>([^<]{0,80})/gi)) {
    if (!/contact|kontakt|iletisim|اتصل|تواصل|联系/i.test(`${m[1]} ${m[2]}`)) continue;
    try {
      const url = new URL(decodeEntities(m[1]), base);
      if (domainOf(url.href) === domainOf(base) && url.href !== base) return url.href;
    } catch {
      // Not a link.
    }
  }
  return null;
}

/** [snippet] is the search result's text, which often holds a phone or email itself. */
export async function readSite(url: string, country: string | null, snippet: string): Promise<SiteFacts> {
  const facts: SiteFacts = {
    reached: false,
    email: null,
    phone: null,
    whatsapp: null,
    siteName: null,
    about: null,
  };
  const domain = domainOf(url);
  const take = (html: string) => {
    const body = html.replace(/<(script|style|svg)\b[\s\S]*?<\/\1>/gi, ' ');
    facts.email ??= pickEmail(body, domain);
    const found = pickPhones(body, country);
    facts.phone ??= found.phone;
    facts.whatsapp ??= found.whatsapp;
  };

  const first = await fetchPage(url);
  if (first) {
    facts.reached = true;
    facts.siteName = meta(first.html, 'og:site_name')?.slice(0, 120) ?? null;
    facts.about = (meta(first.html, 'description') ?? meta(first.html, 'og:description'))?.slice(0, 300) ?? null;
    take(first.html);
    if (!facts.email || !(facts.phone || facts.whatsapp)) {
      const more = contactLink(first.html, first.url);
      const page = more ? await fetchPage(more) : null;
      if (page) take(page.html);
    }
  }
  take(snippet);
  return facts;
}
