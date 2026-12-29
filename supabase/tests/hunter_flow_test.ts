// The whole hunt against a LOCAL copy of the database behind PostgREST, with fake Google, AI and company sites.
//   PGRST=http://localhost:3999 PGRST_JWT_SECRET=... HUNTER_USER=<uuid with a role> HUNTER_VIEWER=<uuid without> \
//   deno test --allow-env --allow-net --allow-read supabase/tests/hunter_flow_test.ts
import { assert, assertEquals } from 'jsr:@std/assert@1';
import { createClient } from 'npm:@supabase/supabase-js@2';
import { resetProviders } from '../functions/_shared/ai_client.ts';
import { runNext } from '../functions/_shared/hunter_worker.ts';

const REST = Deno.env.get('PGRST');
const USER = Deno.env.get('HUNTER_USER')!;
const VIEWER = Deno.env.get('HUNTER_VIEWER')!;

async function token(claims: Record<string, string>) {
  const b64 = (b: Uint8Array | string) =>
    btoa(typeof b === 'string' ? b : String.fromCharCode(...b)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '');
  const text = `${b64('{"alg":"HS256","typ":"JWT"}')}.${b64(JSON.stringify(claims))}`;
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(Deno.env.get('PGRST_JWT_SECRET')!), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return `${text}.${b64(new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(text))))}`;
}

// ── The outside world ──
const world = { ai: 'ok' as 'ok' | 'limited' | 'partial', search: 'ok' as 'ok' | 'down' | 'empty', companies: 12, prefix: 'a', aiCalls: 0, searchBodies: [] as Row[] };
// deno-lint-ignore no-explicit-any
type Row = Record<string, any>;
const realFetch = globalThis.fetch;

function ai(body: Row): Response {
  world.aiCalls++;
  if (world.ai === 'limited') return new Response('Rate limit', { status: 429, headers: { 'retry-after': '1200' } });
  const [system, user] = body.messages.map((m: Row) => m.content as string);
  let results: unknown;
  if (system.startsWith('You plan')) {
    results = { queries: Array.from({ length: 6 }, (_, i) => ({ q: `event companies ${crypto.randomUUID().slice(0, 6)} ${i} Riyadh`, country: 'SA' })) };
  } else {
    const numbers = [...user.matchAll(/^(\d+)\. /gm)].map((m) => Number(m[1]));
    if (system.startsWith('You judge')) {
      const list = numbers.map((n) => ({
        n, name: `Company ${n}`, type: n === 1 ? 'not_a_company' : 'contractor', country: 'SA', need: 30, buyer: 20, geo: 15, about: 'events', why: ['fits'],
      }));
      results = { results: world.ai === 'partial' ? list.slice(0, 2) : list };
    } else results = { results: numbers.map((n) => ({ n, message: `رسالة تجريبية طويلة بما يكفي لتكون مقبولة رقم ${n} للشركة المذكورة` })) };
  }
  return Response.json({ choices: [{ message: { content: JSON.stringify(results) } }], usage: { total_tokens: 100 } });
}

globalThis.fetch = async (input, init) => {
  const req = new Request(input, init);
  const url = new URL(req.url);
  if (url.host === 'supabase.test') {
    if (url.pathname.startsWith('/rest/v1')) {
      return realFetch(REST + url.pathname.slice(8) + url.search, { method: req.method, headers: req.headers, body: req.body ? await req.text() : undefined });
    }
    if (url.pathname.startsWith('/functions/v1/hunter-')) return handlers[url.pathname.slice(21)](req);
    const claims = JSON.parse(atob(req.headers.get('authorization')!.split('.')[1]));
    return Response.json({ id: claims.sub, aud: 'authenticated', email: 'x@example.test' });
  }
  if (url.host === 'google.serper.dev') {
    const body = await req.json();
    world.searchBodies.push(body);
    if (world.search === 'down') return new Response('Not enough credits', { status: 400 });
    if (world.search === 'empty') return Response.json({ organic: [] });
    const i = Number(body.q.match(/(\d) Riyadh/)?.[1] ?? 0);
    const organic = Array.from({ length: Math.ceil(world.companies / 6) }, (_, k) => ({
      link: `https://${world.prefix}${i}x${k}p${body.page}.sa/`, title: `Site ${i} ${k}`, snippet: 'Lighting for events',
    }));
    return Response.json({ organic: [...organic, { link: 'https://www.amazon.sa/x', title: 'LED' }, { link: 'https://x.com/y', title: 'post' }] });
  }
  if (/groq|openrouter|google/.test(url.host)) return ai(await req.json());
  if (url.host.endsWith('.sa')) {
    return new Response(`<html><meta property="og:site_name" content="Shop"><a href="mailto:info@${url.host}">m</a><a href="tel:0112345678">t</a></html>`, { headers: { 'content-type': 'text/html' } });
  }
  return new Response('down', { status: 503 });
};

const env = { SUPABASE_URL: 'http://supabase.test', GROQ_API_KEY: 'x', SERPER_API_KEY: 'x', SUPABASE_SERVICE_ROLE_KEY: '', SUPABASE_ANON_KEY: '', HUNTER_DAILY_LIMIT: '1000' };
const handlers: Record<string, (r: Request) => Promise<Response>> = {};
const background: Promise<unknown>[] = [];
let db: ReturnType<typeof createClient>;

async function setUp() {
  if (db) return;
  env.SUPABASE_SERVICE_ROLE_KEY = await token({ role: 'service_role' });
  env.SUPABASE_ANON_KEY = await token({ role: 'anon' });
  for (const [k, v] of Object.entries(env)) Deno.env.set(k, v);
  // deno-lint-ignore no-explicit-any
  (globalThis as any).EdgeRuntime = { waitUntil: (p: Promise<unknown>) => background.push(p) };
  const serve = Deno.serve;
  for (const name of ['search', 'extract', 'draft']) {
    // deno-lint-ignore no-explicit-any
    (Deno as any).serve = (h: any) => (handlers[name] = h);
    await import(`../functions/hunter-${name}/index.ts`);
  }
  // deno-lint-ignore no-explicit-any
  (Deno as any).serve = serve;
  db = createClient(env.SUPABASE_URL, env.SUPABASE_SERVICE_ROLE_KEY);
}
const settle = async () => { while (background.length) await background.pop(); };
async function call(name: string, body: Row, who: string | null = USER, headers: Record<string, string> = {}) {
  const res = await handlers[name](new Request('http://f/', {
    method: 'POST', body: JSON.stringify(body),
    headers: { ...(who ? { Authorization: `Bearer ${await token({ sub: who, role: 'authenticated' })}` } : {}), ...headers },
  }));
  return { status: res.status, body: await res.json() as Row };
}
// deno-lint-ignore no-explicit-any
const jobRow = async (id: string) => (await (db as any).from('hunter_jobs').select('*').eq('id', id).single()).data as Row;
// deno-lint-ignore no-explicit-any
const leadRows = async (id: string) => (await (db as any).from('hunter_leads').select('*').eq('job_id', id).order('score', { ascending: false })).data as Row[];
// deno-lint-ignore no-explicit-any
const patch = (id: string, f: Row) => (db as any).from('hunter_jobs').update(f).eq('id', id);
const hunt = { industry: 'lighting', products: ['moving head'], target_countries: ['السعودية'], language: 'ar', customer_types: ['contractor', 'bogus'] };
async function start(prefix: string, change: Partial<typeof world> = {}) {
  await settle();
  resetProviders();
  Object.assign(world, { ai: 'ok', search: 'ok', companies: 12, prefix, aiCalls: 0, searchBodies: [] }, change);
  // Do not run into the limits while testing something else.
  // deno-lint-ignore no-explicit-any
  await (db as any).from('hunter_jobs').update({ status: 'failed' }).in('status', ['pending', 'searching', 'scoring', 'drafting']);
  const r = await call('search', hunt);
  assertEquals(r.status, 200, JSON.stringify(r.body));
  await settle();
  return r.body.job_id as string;
}

const test = (name: string, fn: () => Promise<void>) =>
  Deno.test({ name, ignore: !REST, sanitizeOps: false, sanitizeResources: false, fn: async () => { await setUp(); await fn(); } });

test('a hunt runs to the end', async () => {
  const id = await start('one');
  const job = await jobRow(id);
  assertEquals([job.status, job.progress, job.state_code, job.locked_until, job.error_message], ['completed', 100, null, null, null]);
  assertEquals(job.customer_types, ['contractor']);
  const leads = await leadRows(id);
  assertEquals(leads.length, 12);
  assertEquals(job.leads_count, 10); // two were directories
  assertEquals(leads.filter((l) => l.status === 'ignored').length, 2);
  assertEquals([leads[0].score, leads[0].country, leads[0].phone, leads[0].company_type], [85, 'المملكة العربية السعودية', '+966112345678', 'contractor']);
  assert(leads[0].email.startsWith('info@'));
  assertEquals(leads.filter((l) => l.outreach_message).length, 6);
  assertEquals(job.usage, { searches: 6, requests: 5, tokens: 500 }); // plan 1, scores 2, messages 2
  assert(world.searchBodies.every((b) => b.gl === 'sa' && b.num === 10));
});

test('companies found before are not repeated', async () => {
  const id = await start('one');
  const job = await jobRow(id);
  assertEquals([job.status, job.known_skipped], ['completed', 12]);
  assertEquals(world.searchBodies.length, 9); // three second pages
  const again = await start('one');
  assertEquals((await jobRow(again)).state_code, 'only_known');
});

test('a hunt without AI quota waits and then continues', async () => {
  const id = await start('two', { ai: 'limited' });
  let job = await jobRow(id);
  // The template searches all find the same two companies per page.
  assertEquals([job.status, job.state_code, job.attempts, job.locked_until, job.leads_count], ['scoring', 'ai_quota', 0, null, 4]);
  assert(Date.parse(job.next_run_at) > Date.now() + 1000_000);
  assertEquals(await runNext(db, null), null); // not due yet
  Object.assign(world, { ai: 'ok', searchBodies: [] });
  resetProviders();
  await patch(id, { next_run_at: new Date().toISOString() });
  assertEquals(await runNext(db, null), id);
  job = await jobRow(id);
  assertEquals([job.status, job.state_code], ['completed', null]);
  assertEquals(world.searchBodies.length, 0); // no credit was spent twice
});

test('a hunt cut off by the clock or a crash continues', async () => {
  const id = await start('three');
  await patch(id, { status: 'scoring', locked_until: new Date(Date.now() + 60_000).toISOString() });
  // deno-lint-ignore no-explicit-any
  await (db as any).from('hunter_leads').update({ scored_at: null, score: 0 }).eq('job_id', id);
  assertEquals(await runNext(db, id), null); // someone holds it
  await patch(id, { locked_until: new Date(Date.now() - 1000).toISOString() });
  await runNext(db, id, -1);
  assertEquals([(await jobRow(id)).status, (await jobRow(id)).state_code], ['scoring', 'continuing']);
  await patch(id, { next_run_at: null });
  await runNext(db, id);
  assertEquals((await jobRow(id)).status, 'completed');
});

test('companies the AI leaves out are asked again, then reported', async () => {
  const id = await start('four', { ai: 'partial' });
  assertEquals((await jobRow(id)).state_code, 'retrying');
  // Two of each batch of eight per run: 12 companies need 4 runs.
  for (let i = 0; i < 6 && (await jobRow(id)).status !== 'completed'; i++) {
    await patch(id, { next_run_at: null });
    await runNext(db, id);
  }
  const job = await jobRow(id);
  assertEquals(job.status, 'completed');
  assert((await leadRows(id)).filter((l) => l.scored_at).length >= 10);
});

test('search engines down: retried, then failed, then a retry starts again', async () => {
  const id = await start('five', { search: 'down' });
  assertEquals((await jobRow(id)).state_code, 'retrying');
  for (let i = 0; i < 3; i++) {
    await patch(id, { next_run_at: null });
    await runNext(db, id);
  }
  assertEquals([(await jobRow(id)).status, (await jobRow(id)).state_code], ['failed', 'search_unavailable']);
  world.search = 'ok';
  assertEquals((await call('extract', { job_id: id })).body.started, true);
  await settle();
  assertEquals((await jobRow(id)).status, 'completed');
});

test('nothing found', async () => {
  const id = await start('six', { search: 'empty' });
  assertEquals([(await jobRow(id)).status, (await jobRow(id)).state_code], ['failed', 'no_results']);
});

test('one message on request, in another language', async () => {
  const id = await start('seven');
  const lead = (await leadRows(id)).find((l) => l.score > 0 && !l.outreach_message)!;
  const r = await call('draft', { lead_id: lead.id, language: 'en' });
  assertEquals(r.status, 200);
  assertEquals((await leadRows(id)).find((l) => l.id === lead.id)!.outreach_message, r.body.message);
  assertEquals((await call('draft', { lead_id: lead.id }, VIEWER)).status, 403);
  world.ai = 'limited';
  resetProviders();
  assertEquals((await call('draft', { lead_id: lead.id })).body.code, 'ai_quota');
});

test('who may start, retry and use the scheduler door', async () => {
  await start('eight');
  assertEquals((await call('search', hunt, null)).status, 401);
  assertEquals((await call('search', hunt, VIEWER)).status, 403);
  assertEquals((await call('search', { ...hunt, products: [] })).status, 400);
  assertEquals((await call('extract', {}, null, { 'x-hunter-key': 'wrong' })).status, 401);
  assertEquals((await call('extract', { job_id: crypto.randomUUID() })).status, 404);
  // deno-lint-ignore no-explicit-any
  const direct = createClient(env.SUPABASE_URL, env.SUPABASE_ANON_KEY, { global: { headers: { Authorization: `Bearer ${await token({ sub: USER, role: 'authenticated' })}` } } }) as any;
  assert((await direct.from('hunter_jobs').insert({ user_id: USER, industry: 'x' })).error);
  assert((await direct.rpc('hunter_claim_job', {})).error);
  assert((await direct.rpc('hunter_worker_key_ok', { p_key: 'x' })).error);
  assert((await direct.rpc('hunter_usage')).data.searches > 0);
  Deno.env.set('HUNTER_DAILY_LIMIT', '3');
  assertEquals((await call('search', hunt)).body.code, 'daily_limit');
  Deno.env.set('HUNTER_DAILY_LIMIT', '1000');
});
