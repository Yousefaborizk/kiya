// One JSON answer from the cheapest AI provider that is available right now.
// Every provider speaks the OpenAI chat format. Free plans are limited per model,
// so a limited model rests until its limit resets while the next one takes over.
import { safeJsonParse, sleep } from './core.ts';

export type Tier = 'fast' | 'quality';

export interface AIUsage {
  requests: number;
  tokens: number;
}

/** No provider can answer now. Nothing is wrong with the request: try again later. */
export class AIUnavailableError extends Error {
  constructor(public retryAfterSec: number, public limited: boolean, detail: string) {
    super(`No AI provider is available: ${detail}`);
    this.name = 'AIUnavailableError';
  }
}

interface Provider {
  name: string;
  url: string;
  key: string;
  model: string;
  groq?: boolean;
}

const GROQ = 'https://api.groq.com/openai/v1/chat/completions';
const GEMINI = 'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions';
const OPENROUTER = 'https://openrouter.ai/api/v1/chat/completions';

const REQUEST_TIMEOUT_MS = 25_000;
const MAX_WAIT_SEC = 25;

/** Provider name → when it may be used again. Lives as long as the worker does. */
const restingUntil = new Map<string, { at: number; limited: boolean }>();

export function resetProviders() {
  restingUntil.clear();
}

function providers(tier: Tier): Provider[] {
  const groq = Deno.env.get('GROQ_API_KEY');
  const google = Deno.env.get('GOOGLE_AI_KEY');
  const openrouter = Deno.env.get('OPENROUTER_API_KEY');
  const small = { name: 'groq-20b', url: GROQ, key: groq!, model: 'openai/gpt-oss-20b', groq: true };
  const large = { name: 'groq-120b', url: GROQ, key: groq!, model: 'openai/gpt-oss-120b', groq: true };
  const list: Provider[] = groq ? (tier === 'fast' ? [small, large] : [large, small]) : [];
  if (google) {
    list.push({
      name: 'gemini',
      url: GEMINI,
      key: google,
      model: Deno.env.get('GEMINI_MODEL') ?? 'gemini-3.5-flash-lite',
    });
  }
  if (openrouter) {
    // Picks any free model that is up, so it does not break when one is retired.
    list.push({ name: 'openrouter', url: OPENROUTER, key: openrouter, model: 'openrouter/free' });
  }
  return list;
}

function rest(name: string, seconds: number, limited: boolean) {
  restingUntil.set(name, { at: Date.now() + seconds * 1000, limited });
}

/** Seconds from the retry-after header, or from "try again in 1m2.5s". */
export function retryAfterSeconds(header: string | null, body: string): number {
  const fromHeader = Number(header);
  if (header && Number.isFinite(fromHeader)) return Math.max(1, fromHeader);
  const m = body.match(/(?:try again|retry) in (?:(\d+)h)?(?:(\d+)m(?!s))?(?:([\d.]+)s)?/i);
  const total = m ? Number(m[1] ?? 0) * 3600 + Number(m[2] ?? 0) * 60 + Number(m[3] ?? 0) : 0;
  return total > 0 ? Math.ceil(total) : 60;
}

export async function askJson<T>(
  args: {
    system: string;
    user: string;
    tier: Tier;
    maxTokens: number;
    temperature?: number;
    /** Do not start or wait past this time (ms since epoch). */
    deadline: number;
    usage: AIUsage;
    /** Answers that fail this check are treated as bad and the next provider is asked. */
    valid: (data: T) => boolean;
  },
): Promise<{ data: T; provider: string }> {
  const all = providers(args.tier);
  if (all.length === 0) throw new Error('No AI key is configured');
  let lastProblem = '';
  const gaveBadAnswer = new Set<string>();

  for (;;) {
    for (const p of all) {
      if (gaveBadAnswer.has(p.name)) continue;
      if ((restingUntil.get(p.name)?.at ?? 0) > Date.now()) continue;
      const left = args.deadline - Date.now();
      if (left < 3_000) throw new AIUnavailableError(1, false, 'out of time');
      args.usage.requests++;
      try {
        const res = await fetch(p.url, {
          method: 'POST',
          headers: { Authorization: `Bearer ${p.key}`, 'Content-Type': 'application/json' },
          body: JSON.stringify({
            model: p.model,
            messages: [
              { role: 'system', content: args.system },
              { role: 'user', content: args.user },
            ],
            temperature: args.temperature ?? 0.2,
            response_format: { type: 'json_object' },
            ...(p.groq
              ? { max_completion_tokens: args.maxTokens, reasoning_effort: 'low', include_reasoning: false }
              // Other models may think before answering, and that counts too.
              : { max_tokens: args.maxTokens * 2 }),
          }),
          signal: AbortSignal.timeout(Math.min(REQUEST_TIMEOUT_MS, left)),
        });
        if (!res.ok) {
          const body = (await res.text()).slice(0, 500);
          lastProblem = `${p.name} ${res.status}`;
          console.warn(JSON.stringify({ message: 'AI provider refused', provider: p.name, status: res.status, body }));
          if (res.status === 429) rest(p.name, retryAfterSeconds(res.headers.get('retry-after'), body), true);
          // A wrong key, no credit or a retired model does not fix itself in a minute.
          else if ([401, 402, 403, 404].includes(res.status)) rest(p.name, 3600, false);
          else if (res.status >= 500) rest(p.name, 20, false);
          else gaveBadAnswer.add(p.name);
          continue;
        }
        const json = await res.json();
        args.usage.tokens += Number(json.usage?.total_tokens ?? 0);
        const data = safeJsonParse<T>(json.choices?.[0]?.message?.content ?? '');
        if (args.valid(data)) return { data, provider: p.name };
        lastProblem = `${p.name}: unusable answer`;
        gaveBadAnswer.add(p.name);
      } catch (err) {
        const e = err as Error;
        lastProblem = `${p.name}: ${e.message}`;
        console.warn(JSON.stringify({ message: 'AI provider failed', provider: p.name, error: e.message }));
        if (e.name === 'TimeoutError' || e instanceof TypeError) rest(p.name, 20, false);
        else gaveBadAnswer.add(p.name);
      }
    }

    const usable = all.filter((p) => !gaveBadAnswer.has(p.name));
    if (usable.length === 0) throw new Error(`Every AI provider gave an unusable answer. Last: ${lastProblem}`);
    const next = usable
      .map((p) => restingUntil.get(p.name) ?? { at: Date.now(), limited: false })
      .reduce((a, b) => (b.at < a.at ? b : a));
    const waitSec = Math.max(1, Math.ceil((next.at - Date.now()) / 1000));
    if (waitSec > MAX_WAIT_SEC || Date.now() + waitSec * 1000 > args.deadline - 5_000) {
      const limited = usable.some((p) => restingUntil.get(p.name)?.limited);
      throw new AIUnavailableError(waitSec, limited, lastProblem);
    }
    await sleep(waitSec * 1000);
  }
}
