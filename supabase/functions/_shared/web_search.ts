// Google results through Serper (one credit per page of 10), then SearXNG.

export interface SearchResult {
  url: string;
  title: string;
  snippet: string;
}

export interface SearchQuery {
  q: string;
  /** ISO country code to search from, or null. */
  country: string | null;
  page: number;
}

const PUBLIC_INSTANCES = ['https://searx.be', 'https://search.inetol.net', 'https://baresearch.org'];

function queryLanguage(q: string): string {
  if (/[\u0600-\u06FF]/.test(q)) return 'ar';
  if (/[\u4E00-\u9FFF]/.test(q)) return 'zh-cn';
  return 'en';
}

export async function webSearch(
  query: SearchQuery,
  usage: { searches: number },
): Promise<SearchResult[]> {
  const problems: string[] = [];
  const key = Deno.env.get('SERPER_API_KEY');
  if (key) {
    try {
      const res = await fetch('https://google.serper.dev/search', {
        method: 'POST',
        headers: { 'X-API-KEY': key, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          q: query.q,
          num: 10,
          page: query.page,
          hl: queryLanguage(query.q),
          ...(query.country ? { gl: query.country.toLowerCase() } : {}),
        }),
        signal: AbortSignal.timeout(12_000),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status} ${(await res.text()).slice(0, 200)}`);
      usage.searches++;
      const data = await res.json();
      // An empty page is an answer: asking another engine would not cost less.
      // deno-lint-ignore no-explicit-any
      return clean((data.organic ?? []).map((r: any) => ({ url: r.link, title: r.title, snippet: r.snippet })));
    } catch (err) {
      problems.push(`serper: ${(err as Error).message}`);
    }
  }

  const own = Deno.env.get('SEARXNG_URL');
  for (const base of own ? [own, ...PUBLIC_INSTANCES] : PUBLIC_INSTANCES) {
    try {
      const params = new URLSearchParams({
        q: query.q, format: 'json', language: queryLanguage(query.q).slice(0, 2), pageno: String(query.page),
      });
      const res = await fetch(`${base}/search?${params}`, {
        headers: { Accept: 'application/json' },
        signal: AbortSignal.timeout(6_000),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      // deno-lint-ignore no-explicit-any
      const found = clean((data.results ?? []).map((r: any) => ({ url: r.url, title: r.title, snippet: r.content })));
      if (found.length > 0) return found.slice(0, 10);
    } catch (err) {
      problems.push(`${base}: ${(err as Error).message}`);
    }
  }
  throw new Error(`Search failed. ${problems.join(' | ')}`);
}

// deno-lint-ignore no-explicit-any
function clean(rows: any[]): SearchResult[] {
  return rows
    .filter((r) => typeof r.url === 'string' && typeof r.title === 'string' && r.title.trim())
    .map((r) => ({ url: r.url, title: r.title.trim(), snippet: String(r.snippet ?? '').trim() }));
}

export function domainOf(url: string): string | null {
  try {
    return new URL(url).hostname.replace(/^www\./, '').toLowerCase();
  } catch {
    return null;
  }
}

// Sites that are never a customer. A name without a dot matches in any country (amazon.eg, noon.com).
const NOT_COMPANIES = [
  'wikipedia.org', 'youtube', 'facebook.com', 'twitter.com', 'x.com', 'instagram.com', 'linkedin.com',
  'pinterest', 'reddit.com', 'quora.com', 'medium.com', 'tiktok.com', 'yelp', 'tripadvisor',
  'yellowpages', 'yellow-pages', 'saudiyellowpagesonline', 'kompass', 'europages', 'tradekey', 'dnb.com',
  'amazon', 'ebay', 'noon.com', 'jumia', 'ubuy', 'alibaba.com', 'aliexpress', 'indiamart.com', 'tradeindia.com',
  'exportersindia.com', 'made-in-china.com', 'globalsources.com', 'dhgate.com', 'opensooq.com', 'dubizzle', 'olx',
  'glassdoor', 'indeed', 'monster.com', 'bayt.com', 'wuzzuf.net', 'naukrigulf.com',
  'crunchbase.com', 'zoominfo.com', 'rocketreach.co', 'revenuebase.ai', 'ensun.io', 'sortlist.com', 'clutch.co',
  'volza.com', 'factorya.net', 'the-saudi.net', 'bloomberg.com', 'reuters.com', 'forbes.com', 'statista.com',
  'bbc.com', 'cnn.com', 'nytimes.com', 'theguardian.com', 'tradearabia.com', 'zhihu.com', 'sohu.com', 'baidu.com',
  'mordorintelligence.com', 'grandviewresearch.com', 'researchandmarkets.com', 'scribd.com', 'issuu.com',
];

const LIST_TITLE =
  /^(the\s+)?(top|best)?\s*\d+\s+(best|top|leading|biggest|largest)\b|^top\s+\d+|\b(list of|directory|buyer'?s guide|market (size|report|share)|how to|what is|job vacancies|jobs in)\b|^(أفضل|اهم|أهم)\s+\d+|دليل\s+(شركات|الشركات|المصانع)|وظائف/i;

/** Directories, marketplaces, news, lists and files: dropped before any AI is paid to read them. */
export function isJunk(r: SearchResult): boolean {
  const domain = domainOf(r.url);
  if (!domain || !/^https?:/i.test(r.url)) return true;
  const labels = domain.split('.');
  if (NOT_COMPANIES.some((b) => (b.includes('.') ? domain === b || domain.endsWith(`.${b}`) : labels.includes(b)))) {
    return true;
  }
  if (labels.some((l) => ['gov', 'edu', 'mil'].includes(l))) return true;
  if (/\.(pdf|docx?|xlsx?|pptx?)([?#]|$)/i.test(r.url)) return true;
  return LIST_TITLE.test(r.title);
}
