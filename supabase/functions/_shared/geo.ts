// Country names as people type them (Arabic, English, Chinese) → ISO codes.

const ALIASES: Record<string, string> = {
  uae: 'AE', emirates: 'AE', dubai: 'AE', ksa: 'SA', saudi: 'SA', usa: 'US', america: 'US',
  uk: 'GB', britain: 'GB', england: 'GB', turkey: 'TR', korea: 'KR', 'south korea': 'KR',
  'ivory coast': 'CI', palestine: 'PS', syria: 'SY', russia: 'RU', 'hong kong': 'HK',
  // Written out, so the main markets work even without full language data.
  egypt: 'EG', 'saudi arabia': 'SA', 'united arab emirates': 'AE', kuwait: 'KW', qatar: 'QA',
  bahrain: 'BH', oman: 'OM', jordan: 'JO', iraq: 'IQ', lebanon: 'LB', libya: 'LY', morocco: 'MA',
  algeria: 'DZ', tunisia: 'TN', sudan: 'SD', yemen: 'YE', china: 'CN', germany: 'DE', france: 'FR',
  مصر: 'EG', سعوديه: 'SA', امارات: 'AE', دبي: 'AE', كويت: 'KW', قطر: 'QA', بحرين: 'BH',
  عمان: 'OM', سلطنه_عمان: 'OM', اردن: 'JO', عراق: 'IQ', لبنان: 'LB', ليبيا: 'LY', مغرب: 'MA',
  جزاير: 'DZ', تونس: 'TN', سودان: 'SD', يمن: 'YE', سوريا: 'SY', فلسطين: 'PS', صين: 'CN',
  امريكا: 'US', بريطانيا: 'GB', انجلترا: 'GB', المانيا: 'DE', فرنسا: 'FR', تركيا: 'TR',
  埃及: 'EG', 沙特: 'SA', 阿联酋: 'AE', 中国: 'CN', 美国: 'US', 英国: 'GB',
};

function normalize(name: string): string {
  return name.trim().toLowerCase()
    .replace(/[\u064B-\u0652\u0640]/g, '')
    .replace(/[أإآ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/[ئء]/g, 'ي')
    .replace(/[.'’]/g, '')
    .replace(/^the\s+/, '').replace(/^ال/, '')
    .replace(/\s+/g, ' ');
}

let index: Map<string, string> | null = null;

function buildIndex(): Map<string, string> {
  const map = new Map<string, string>();
  const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  for (const lang of ['en', 'ar', 'zh']) {
    const names = new Intl.DisplayNames([lang], { type: 'region', fallback: 'none' });
    for (const a of letters) {
      for (const b of letters) {
        // Codes of countries that no longer exist share a name with today's (DD and DE).
        if (new Intl.Locale(`und-${a}${b}`).region !== a + b) continue;
        const name = names.of(a + b);
        if (name && !map.has(normalize(name))) map.set(normalize(name), a + b);
      }
    }
  }
  for (const [name, code] of Object.entries(ALIASES)) map.set(normalize(name.replace('_', ' ')), code);
  return map;
}

export function countryCode(name: string | null | undefined): string | null {
  if (!name?.trim()) return null;
  index ??= buildIndex();
  const found = index.get(normalize(name));
  if (found) return found;
  return /^[A-Za-z]{2}$/.test(name.trim()) && countryName(name.trim(), 'en') ? name.trim().toUpperCase() : null;
}

/** Null when the code is not a country. */
export function countryName(code: string, lang: string): string | null {
  if (!/^[A-Za-z]{2}$/.test(code)) return null;
  const names = new Intl.DisplayNames([lang, 'en'], { type: 'region', fallback: 'none' });
  return names.of(code.toUpperCase()) ?? null;
}

const LANGUAGE: Record<string, string> = {
  ar: 'EG SA AE KW QA BH OM JO IQ LB LY MA DZ TN SD YE SY PS MR',
  zh: 'CN TW HK MO',
  fr: 'FR SN CI CM ML BF NE TG BJ GA CG CD MG',
  es: 'ES MX AR CO CL PE EC UY PY BO VE GT CR PA DO',
  pt: 'PT BR AO MZ',
  de: 'DE AT',
  tr: 'TR',
  ru: 'RU BY KZ',
  it: 'IT',
};

/** The language to write to a company in this country. */
export function businessLanguage(code: string | null): string {
  if (!code) return 'en';
  return Object.keys(LANGUAGE).find((l) => LANGUAGE[l].split(' ').includes(code)) ?? 'en';
}

const DIAL: Record<string, string> = {
  EG: '20', SA: '966', AE: '971', KW: '965', QA: '974', BH: '973', OM: '968', JO: '962', IQ: '964',
  LB: '961', LY: '218', MA: '212', DZ: '213', TN: '216', SD: '249', YE: '967', CN: '86', TR: '90',
  DE: '49', FR: '33', GB: '44', US: '1', CA: '1', IN: '91', NG: '234', KE: '254', ZA: '27',
};

export function dialCode(code: string | null): string | null {
  return code ? DIAL[code] ?? null : null;
}
