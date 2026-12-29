// deno test --allow-env --allow-net supabase/tests/hunter_test.ts
import { assert, assertEquals, assertRejects } from 'jsr:@std/assert@1';
import { AIUnavailableError, askJson, resetProviders, retryAfterSeconds } from '../functions/_shared/ai_client.ts';
import { businessLanguage, countryCode, countryName } from '../functions/_shared/geo.ts';
import { isPublicUrl, pickEmail, pickPhones, toInternational } from '../functions/_shared/site_contacts.ts';
import { isJunk } from '../functions/_shared/web_search.ts';
import { fallbackQueries, scoreFields, STRONG_SCORE } from '../functions/_shared/hunter_worker.ts';

Deno.test('countries are understood in the three languages', () => {
  for (const [name, code] of Object.entries({
    Egypt: 'EG', 'saudi arabia': 'SA', UAE: 'AE', KSA: 'SA', 'the Netherlands': 'NL', germany: 'DE',
    مصر: 'EG', السعودية: 'SA', السعوديه: 'SA', 'الإمارات': 'AE', الكويت: 'KW', الجزائر: 'DZ', ألمانيا: 'DE', 'سلطنة عمان': 'OM',
    'المملكة العربية السعودية': 'SA', 埃及: 'EG', 德国: 'DE', 沙特阿拉伯: 'SA',
  })) assertEquals(countryCode(name), code, name);
  assertEquals(countryCode('Atlantis'), null);
  assertEquals(countryCode(''), null);
  assertEquals(countryName('EG', 'ar'), 'مصر');
  assertEquals(countryName('', 'en'), null);
  assertEquals(businessLanguage('SA'), 'ar');
  assertEquals(businessLanguage('FR'), 'fr');
  assertEquals(businessLanguage(null), 'en');
});

Deno.test('directories, marketplaces, lists and files are dropped, companies are kept', () => {
  const r = (url: string, title = 'Acme Lighting') => ({ url, title, snippet: '' });
  for (const [url, title] of [
    ['https://sa.kompass.com/c/x', 'Alrouf'], ['https://www.amazon.eg/x', 'LED'], ['https://importer.tradekey.com/a', 'x'],
    ['https://a.com/x.pdf', 'Catalogue'], ['https://a.com', 'Top 9 Event lighting equipment suppliers'],
    ['https://a.com', 'The 10 Best Theatre Lighting Firms'], ['https://a.com', 'أفضل 10 شركات إضاءة'],
    ['https://trade.gov.sa/x', 'Ministry'], ['ftp://a.com', 'x'], ['https://yellowpages.com.eg/x', 'x'],
  ]) assert(isJunk(r(url, title)), `${url} ${title}`);
  for (const [url, title] of [
    ['https://whitelight.sa/', 'White Light'], ['https://indexlights.com', 'Index Lights - Lighting Company in KSA'],
    ['https://3dlighting.com', '3D Lighting Co'], ['https://a.com', 'Best Lighting company in Saudi Arabia'],
  ]) assert(!isJunk(r(url, title)), `${url} ${title}`);
});

Deno.test('contacts are read from a page', () => {
  const html = `<img src="logo@2x.png"><a href="mailto:Info@acme.sa">x</a> ahmed@gmail.com sales&#64;acme.sa
    <a href="tel:0112345678">call</a> <a href="https://wa.me/966501234567?text=hi">wa</a>`;
  assertEquals(pickEmail(html, 'acme.sa'), 'sales@acme.sa');
  assertEquals(pickEmail('<img src="a@2x.png"> you@example.com', null), null);
  assertEquals(pickPhones(html, 'SA'), { phone: '+966112345678', whatsapp: '+966501234567' });
  assertEquals(pickPhones('<p>Tel: +966 11 812 8181</p>', null).phone, '+966118128181');
  assertEquals(pickPhones('<p>order 20261229 12345678</p>', 'EG'), { phone: null, whatsapp: null });
  assertEquals(pickPhones('<a href="https://api.whatsapp.com/send?phone=201012345678&text=x">', null).whatsapp, '+201012345678');
  assertEquals(toInternational('01012345678', 'EG'), '+201012345678');
  assertEquals(toInternational('0020 101 234 5678', null), '+201012345678');
  assertEquals(toInternational('01012345678', null), null);
  assertEquals(toInternational('123', 'EG'), null);
});

Deno.test('only public web addresses are opened', () => {
  for (const u of ['http://127.0.0.1/', 'http://169.254.169.254/x', 'http://localhost/', 'http://a.internal/', 'file:///etc/passwd', 'http://a.com:8080/', 'http://[::1]/', 'http://2130706433/']) {
    assert(!isPublicUrl(u), u);
  }
  assert(isPublicUrl('https://www.acme.com.sa/en/contact'));
});

Deno.test('a score is the sum of its parts, and a directory is hidden', () => {
  const lead = { email: 'a@b.c', phone: null, whatsapp: '+20', website: 'https://b.c', status: 'new' };
  const base = { n: 1, name: 'B', type: 'importer', country: 'EG', need: 999, buyer: 20, geo: 15, about: 'x', why: ['a', 'b', 'c'] };
  const f = scoreFields(base, lead, 'ar');
  assertEquals(f.score, 40 + 20 + 15 + 20);
  assertEquals(f.country, 'مصر');
  assertEquals(f.score_reasons.length, 2);
  assertEquals(f.company_name, undefined); // one letter is not a name
  // A competitor never reaches the strong score, however easy it is to reach.
  assertEquals(scoreFields({ ...base, type: 'manufacturer', buyer: 5 }, lead, 'ar').score, STRONG_SCORE - 5);
  const junk = scoreFields({ ...base, type: 'not_a_company' }, lead, 'ar');
  assertEquals([junk.score, junk.status], [0, 'ignored']);
  assertEquals(scoreFields({ ...base, type: 'not_a_company' }, { ...lead, status: 'saved' }, 'ar').status, undefined);
});

Deno.test('searches can be made without AI', () => {
  const q = fallbackQueries({ products: ['led screen'], target_countries: ['مصر', 'Germany'] });
  assertEquals(q.length, 6);
  assertEquals(new Set(q.map((x) => x.country)), new Set(['EG', 'DE']));
});

Deno.test('retry-after is read from the header or the text', () => {
  assertEquals(retryAfterSeconds('7', ''), 7);
  assertEquals(retryAfterSeconds(null, 'Please try again in 7m12.5s.'), 433);
  assertEquals(retryAfterSeconds(null, 'Please try again in 850ms.'), 60);
  assertEquals(retryAfterSeconds(null, '?'), 60);
});

const realFetch = globalThis.fetch;
function withAI(answer: (model: string) => Response): string[] {
  resetProviders();
  for (const k of ['GROQ_API_KEY', 'OPENROUTER_API_KEY']) Deno.env.set(k, 'x');
  Deno.env.delete('GOOGLE_AI_KEY');
  const asked: string[] = [];
  globalThis.fetch = (_url, init) => {
    const { model } = JSON.parse(init!.body as string);
    asked.push(model);
    return Promise.resolve(answer(model));
  };
  return asked;
}
const small = (m: string) => m.endsWith('-20b');
const said = (content: string) => Response.json({ choices: [{ message: { content } }], usage: { total_tokens: 10 } });
const ask = (usage = { requests: 0, tokens: 0 }, deadline = Date.now() + 20_000) =>
  askJson<{ ok: boolean }>({ system: 's', user: 'u', tier: 'fast', maxTokens: 10, deadline, usage, valid: (d) => d.ok === true });

Deno.test('a limited or broken provider is skipped and rests', async () => {
  const asked = withAI((m) =>
    small(m) ? new Response('limit', { status: 429, headers: { 'retry-after': '90' } })
      : m.includes('120b') ? said('not json') : said('```json\n{"ok":true,}\n```')
  );
  const usage = { requests: 0, tokens: 0 };
  assertEquals((await ask(usage)).provider, 'openrouter');
  assertEquals(usage, { requests: 3, tokens: 20 });
  await ask();
  assertEquals(asked.filter((m) => small(m)).length, 1); // still resting
  globalThis.fetch = realFetch;
});

Deno.test('a short limit is waited for, a long one is reported', async () => {
  let n = 0;
  withAI((m) => small(m) && n++ > 0 ? said('{"ok":true}') : new Response('', { status: 429, headers: { 'retry-after': small(m) ? '1' : '900' } }));
  assertEquals((await ask()).data.ok, true);
  withAI(() => new Response('', { status: 429, headers: { 'retry-after': '900' } }));
  const err = await assertRejects(() => ask(), AIUnavailableError);
  assert(err.limited && err.retryAfterSec > 890);
  globalThis.fetch = realFetch;
});
