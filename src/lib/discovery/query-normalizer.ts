import type { NormalizedSearchQuery } from './types';

/**
 * Comprehensive marketplace concept & alternative-name dictionary.
 * Maps buyer search terms, regional trade expressions, abbreviations, and common variations
 * to canonical marketplace concepts across Products and Services.
 */
export const MARKETPLACE_CONCEPT_SYNONYMS: Record<string, string[]> = {
  wc: ['water closet', 'toilet', 'commode', 'sanitary ware', 'lavatory', 'cistern'],
  'water closet': ['wc', 'toilet', 'commode', 'one piece toilet', 'two piece toilet', 'wall hung toilet', 'sanitary ware'],
  toilet: ['water closet', 'wc', 'commode', 'sanitary ware', 'lavatory', 'smart toilet', 'bidet'],
  toilets: ['toilet', 'water closet', 'wc', 'commode', 'sanitary ware'],
  commode: ['toilet', 'water closet', 'wc', 'sanitary ware', 'lavatory'],
  lavatory: ['toilet', 'water closet', 'wc', 'wash basin', 'basin', 'sanitary ware'],
  bidet: ['smart toilet', 'toilet', 'water closet', 'sanitary ware'],
  basin: ['wash hand basin', 'washbasin', 'wash basin', 'countertop basin', 'pedestal basin', 'vanity basin', 'sink'],
  basins: ['basin', 'wash hand basin', 'washbasin', 'wash basin', 'countertop basin', 'pedestal basin'],
  washbasin: ['wash basin', 'wash hand basin', 'basin', 'countertop basin', 'pedestal basin', 'vanity'],
  'wash hand basin': ['wash basin', 'hand basin', 'bathroom sink', 'ceramic basin', 'washbasin', 'basin', 'countertop basin', 'pedestal basin', 'vanity basin'],
  'wash basin': ['wash hand basin', 'washbasin', 'hand basin', 'bathroom sink', 'ceramic basin', 'basin'],
  vanity: ['vanity basin', 'cabinet basin', 'wash basin', 'bathroom cabinet', 'countertop basin'],
  pedestal: ['pedestal basin', 'wash hand basin', 'wash basin', 'standing basin'],
  sink: ['kitchen sink', 'wash basin', 'workstation sink', 'nano sink', 'double bowl', 'single bowl'],
  sinks: ['sink', 'kitchen sink', 'wash basin', 'workstation sink', 'nano sink'],
  'kitchen sink': ['sink', 'workstation sink', 'nano sink', 'double bowl', 'single bowl', 'stainless sink'],
  faucet: ['tap', 'mixer', 'water tap', 'pillar tap', 'kitchen mixer', 'basin mixer'],
  tap: ['faucet', 'mixer', 'water tap', 'pillar tap', 'basin mixer'],
  mixer: ['faucet', 'tap', 'basin mixer', 'kitchen mixer', 'shower mixer'],
  tile: ['tiles', 'porcelain', 'ceramic', 'vitrified', 'floor tile', 'wall tile', 'marble', 'slab'],
  tiles: ['tile', 'porcelain', 'ceramic', 'vitrified', 'floor tile', 'wall tile', 'marble', 'slab'],
  porcelain: ['tile', 'tiles', 'vitrified', 'ceramic', 'glazed', 'polished', 'matt', 'floor tile'],
  ceramic: ['tile', 'tiles', 'porcelain', 'wall tile', 'floor tile', 'glazed'],
  vitrified: ['porcelain', 'tile', 'tiles', 'floor tile', 'polished tile'],
  marble: ['tile', 'tiles', 'porcelain', 'granite', 'onyx', 'carrara', 'calacatta', 'stone', 'slab'],
  granite: ['marble', 'stone', 'tile', 'tiles', 'porcelain', 'slab'],
  door: ['doors', 'security door', 'pivot door', 'wooden door', 'flush door', 'steel door', 'armored door', 'turkey door'],
  doors: ['door', 'security door', 'pivot door', 'wooden door', 'flush door', 'steel door', 'armored door', 'turkey door'],
  'turkey door': ['security door', 'armored door', 'steel door', 'pivot door', 'luxury door', 'entrance door'],
  'turkish door': ['security door', 'turkey door', 'armored door', 'steel door', 'pivot door'],
  'turkish security door': ['security door', 'turkey door', 'armored door', 'steel door', 'pivot door', 'entrance door', 'doors'],
  'security door': ['armored door', 'steel door', 'turkey door', 'pivot door', 'entrance door', 'doors'],
  'armored door': ['security door', 'steel door', 'turkey door', 'pivot door', 'doors'],
  'pivot door': ['security door', 'entrance door', 'luxury door', 'turkey door', 'armored door'],
  'interior door': ['room door', 'wooden door', 'wpc door', 'flush door', 'panel door', 'mdf door'],
  'room door': ['interior door', 'wooden door', 'wpc door', 'flush door', 'panel door'],
  'flush door': ['interior door', 'wooden door', 'wpc door', 'room door', 'mdf door'],
  wpc: ['wood plastic composite', 'waterproof door', 'interior door', 'flush door', 'fluted panel'],
  pop: ['plaster of paris', 'gypsum', 'ceiling', 'suspended ceiling', 'drywall', 'screeding'],
  plumber: ['plumbing', 'pipe fitting', 'sanitary installation', 'water heater', 'drainage', 'leak repair'],
  plumbing: ['plumber', 'pipe fitting', 'sanitary installation', 'bathroom installation'],
  tiler: ['tiling', 'tile installation', 'flooring', 'marble installation'],
  tiling: ['tiler', 'tile installation', 'flooring', 'marble laying'],
  electrician: ['electrical', 'wiring', 'inverter', 'solar installation', 'lighting'],
  electrical: ['electrician', 'wiring', 'inverter', 'solar', 'power installation'],
  painter: ['painting', 'screeding', 'wall finishing', 'wallpaper', 'interior decoration'],
  painting: ['painter', 'screeding', 'wall finishing', 'emulsion', 'satin', 'texcote'],
  carpenter: ['carpentry', 'woodwork', 'cabinetry', 'wardrobe', 'kitchen cabinet', 'door installation'],
  solar: ['inverter', 'solar panel', 'lithium battery', 'renewable energy', 'backup power'],
  cctv: ['security camera', 'surveillance', 'access control', 'smart lock', 'automation'],
  ac: ['air conditioner', 'hvac', 'cooling', 'split unit', 'ventilation'],
  oniks: ['oniks365', 'onyx', 'sanitary ware', 'toilet', 'sink', 'basin'],
  onyx: ['oniks365', 'oniks', 'marble', 'sanitary ware', 'toilet', 'sink', 'basin'],
  solidas: ['solidas tiles and marble', 'tiles', 'marble', 'doors', 'security door'],
};

const KNOWN_LOCATIONS = [
  'abuja',
  'lagos',
  'port harcourt',
  'kano',
  'ibadan',
  'enugu',
  'aba',
  'onitsha',
  'owerri',
  'asaba',
  'benin',
  'uyo',
  'calabar',
  'jos',
  'kaduna',
  'warri',
  'dei-dei',
  'deidei',
  'dei dei',
  'wuse',
  'gwarinpa',
  'maitama',
  'garki',
  'kubwa',
  'lugbe',
  'jabi',
  'utako',
  'lekki',
  'ikeja',
  'victoria island',
  'surulere',
  'alaba',
  'trade fair',
];

const STOP_WORDS = new Set([
  'in',
  'at',
  'near',
  'around',
  'from',
  'for',
  'with',
  'and',
  'or',
  'the',
  'a',
  'an',
  'of',
  'to',
  'on',
]);

const TYPO_REPLACEMENTS: Record<string, string> = {
  porcelian: 'porcelain',
  vitrifed: 'vitrified',
  marbel: 'marble',
  dor: 'door',
  dors: 'doors',
  watr: 'water',
  wter: 'water',
  clost: 'closet',
};

/**
 * Compute bounded Levenshtein edit distance between two short tokens for typo tolerance.
 */
export function editDistance(a: string, b: string): number {
  if (a === b) return 0;
  if (a.length === 0) return b.length;
  if (b.length === 0) return a.length;
  if (Math.abs(a.length - b.length) > 3) return Math.abs(a.length - b.length);

  const matrix: number[][] = Array.from({ length: a.length + 1 }, (_, i) => [i]);
  for (let j = 0; j <= b.length; j++) matrix[0][j] = j;

  for (let i = 1; i <= a.length; i++) {
    for (let j = 1; j <= b.length; j++) {
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      matrix[i][j] = Math.min(
        matrix[i - 1][j] + 1,
        matrix[i][j - 1] + 1,
        matrix[i - 1][j - 1] + cost
      );
    }
  }
  return matrix[a.length][b.length];
}

/**
 * Contextual Measurement & Dimension Parser.
 * Recognizes dimension expressions such as:
 * - "60 x 120", "60x120", "60 by 120", "60*120", "60-120", "60×120", "60x120cm", "600x600mm"
 * - Shorthand trade sizes like "2 by 2" / "2x2", "2ft by 4ft"
 * Does NOT corrupt non-measurement phrases like "2 doors by Solidas" or "phase 2".
 */
export function parseContextualMeasurements(input: string): {
  dimensions: string[];
  canonicalDimension: string | null;
  normalizedText: string;
} {
  if (!input || !input.trim()) {
    return { dimensions: [], canonicalDimension: null, normalizedText: '' };
  }

  const dimensionsSet = new Set<string>();
  let canonicalDimension: string | null = null;
  let normalizedText = input;

  // Match explicit 2D measurements: e.g., 60 x 120, 60 by 120, 60*120, 60-120 (when >= 10), 600x1200mm, 2ft by 4ft
  const dimRegex = /\b(\d{1,4})\s*(?:ft|cm|mm|m|in|inch)?\s*(?:x|by|\*|×|-)\s*(\d{1,4})\s*(cm|mm|m|in|inch|ft)?\b/gi;

  normalizedText = normalizedText.replace(dimRegex, (fullMatch, rawD1: string, rawD2: string, rawUnit?: string) => {
    // Avoid non-measurement phrasing like "2 doors by Solidas"
    if (/\b(?:door|doors|seller|store|item|phase|room|bedroom)\b/i.test(fullMatch)) {
      return fullMatch;
    }

    const d1 = parseInt(rawD1, 10);
    const d2 = parseInt(rawD2, 10);
    const unit = (rawUnit || '').toLowerCase();

    // If hyphenated (e.g. "60-120"), only treat as dimension if both numbers look like standard product sizes (e.g. 20..2400)
    if (fullMatch.includes('-') && (d1 < 15 || d2 < 15)) {
      return fullMatch;
    }

    // Handle "2 by 2" / "2x2" trade shorthand for 60x60cm tiles
    if (d1 === 2 && d2 === 2 && (!unit || unit === 'ft')) {
      const canonical = '60x60';
      if (!canonicalDimension) canonicalDimension = canonical;
      dimensionsSet.add('60x60');
      dimensionsSet.add('60 x 60 cm');
      dimensionsSet.add('600x600');
      return '60x60 60 x 60 cm';
    }

    // Handle "2 by 4" / "2ft by 4ft" trade shorthand for 60x120cm tiles
    if (((d1 === 2 && d2 === 4) || (d1 === 4 && d2 === 2)) && (!unit || unit === 'ft' || fullMatch.includes('ft'))) {
      const canonical = '60x120';
      if (!canonicalDimension) canonicalDimension = canonical;
      dimensionsSet.add('60x120');
      dimensionsSet.add('60 x 120 cm');
      dimensionsSet.add('600x1200');
      return '60x120 60 x 120 cm';
    }

    if (d1 <= 0 || d2 <= 0) return fullMatch;

    const primary = `${d1}x${d2}`;
    const reversed = `${d2}x${d1}`;
    const spaced = `${d1} x ${d2}`;
    if (!canonicalDimension) canonicalDimension = primary;

    dimensionsSet.add(primary);
    dimensionsSet.add(reversed);
    dimensionsSet.add(spaced);

    if (unit) {
      dimensionsSet.add(`${d1}x${d2}${unit}`);
      dimensionsSet.add(`${d1} x ${d2} ${unit}`);
    }

    // Cross-normalize between cm and mm for standard building material dimensions
    if (unit === 'cm' || (!unit && d1 >= 10 && d1 <= 300 && d2 >= 10 && d2 <= 300)) {
      dimensionsSet.add(`${d1}x${d2}cm`);
      dimensionsSet.add(`${d1} x ${d2} cm`);
      dimensionsSet.add(`${d1 * 10}x${d2 * 10}`);
      dimensionsSet.add(`${d1 * 10}x${d2 * 10}mm`);
    } else if (unit === 'mm' || (!unit && d1 >= 100 && d2 >= 100 && d1 % 10 === 0 && d2 % 10 === 0)) {
      const cm1 = d1 / 10;
      const cm2 = d2 / 10;
      dimensionsSet.add(`${d1}x${d2}mm`);
      dimensionsSet.add(`${cm1}x${cm2}`);
      dimensionsSet.add(`${cm1}x${cm2}cm`);
      dimensionsSet.add(`${cm1} x ${cm2} cm`);
      canonicalDimension = `${cm1}x${cm2}`;
    }

    return `${primary} ${spaced}${unit ? ' ' + unit : ''}`;
  });

  // Also detect single-dimension millimeter specs like "400mm" -> "40cm"
  const singleMmRegex = /\b(\d{2,4})\s*mm\b/gi;
  for (const match of input.matchAll(singleMmRegex)) {
    const val = parseInt(match[1], 10);
    if (val >= 100 && val <= 3000) {
      dimensionsSet.add(`${val}mm`);
      if (val % 10 === 0) {
        dimensionsSet.add(`${val / 10}cm`);
      }
    }
  }

  return {
    dimensions: Array.from(dimensionsSet),
    canonicalDimension,
    normalizedText,
  };
}

export function extractContextualDimensions(input: string): string[] {
  return parseContextualMeasurements(input).dimensions;
}

/**
 * Normalize singular/plural forms for common English marketplace nouns without over-stemming.
 */
export function normalizeSingularToken(word: string): string {
  if (word.length <= 3) return word;
  if (word === 'tiles') return 'tile';
  if (word === 'doors') return 'door';
  if (word === 'sinks') return 'sink';
  if (word === 'basins') return 'basin';
  if (word === 'toilets') return 'toilet';
  if (word === 'faucets') return 'faucet';
  if (word === 'mixers') return 'mixer';
  if (word === 'cabinets') return 'cabinet';
  if (word === 'services') return 'service';
  if (word.endsWith('ies') && word.length > 4) return word.slice(0, -3) + 'y';
  if (word.endsWith('s') && !word.endsWith('ss') && !word.endsWith('us') && !word.endsWith('is') && word !== 'oniks') {
    return word.slice(0, -1);
  }
  return word;
}

/**
 * Full Multi-Stage Search Query Normalizer (Stages A, B, D, E).
 */
export function normalizeMarketplaceSearchQuery(rawInput: string | null | undefined): NormalizedSearchQuery {
  const raw = (rawInput ?? '').trim();
  if (!raw) {
    return {
      raw: '',
      normalized: '',
      cleanedQuery: '',
      tokens: [],
      dimensions: [],
      canonicalDimension: null,
      expandedTerms: [],
      expandedQuery: '',
      inferredLocation: null,
      hasMeasurement: false,
    };
  }

  // Stage A: Unicode NFKD accent removal + lowercase + whitespace collapse
  let unicodeClean = raw
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/\s+/g, ' ')
    .trim();

  // Apply explicit typo corrections directly to normalized string
  for (const [typo, correct] of Object.entries(TYPO_REPLACEMENTS)) {
    const typoRegex = new RegExp(`\\b${typo}\\b`, 'gi');
    if (typoRegex.test(unicodeClean)) {
      unicodeClean = unicodeClean.replace(typoRegex, correct);
    }
  }

  // Stage B: Contextual Measurement & Dimension Parser
  const { dimensions, canonicalDimension, normalizedText } = parseContextualMeasurements(unicodeClean);

  // Detect known location mentions in the query (e.g. "tiles in abuja", "sink dei-dei")
  let inferredLocation: string | null = null;
  for (const loc of KNOWN_LOCATIONS) {
    const locRegex = new RegExp(`\\b${loc.replace(/[-/\\^$*+?.()|[\]{}]/g, '\\$&')}\\b`, 'i');
    if (locRegex.test(unicodeClean)) {
      inferredLocation = loc === 'deidei' || loc === 'dei dei' ? 'Dei-Dei' : loc;
      break;
    }
  }

  // Remove conversational filler words while preserving dimensions and meaningful tokens
  const rawTokens = normalizedText
    .replace(/[^a-z0-9-]+/g, ' ')
    .split(/\s+/)
    .map((t) => t.trim())
    .filter((t) => t.length >= 2 && !STOP_WORDS.has(t));

  const tokensSet = new Set<string>();
  for (const tok of rawTokens) {
    tokensSet.add(tok);
    const singular = normalizeSingularToken(tok);
    if (singular.length >= 2) {
      tokensSet.add(singular);
    }
  }

  const tokens = Array.from(tokensSet);
  const cleanedQuery = rawTokens.join(' ') || unicodeClean;

  // Stage D & E: Concept Synonym & Typo-Tolerant Vocabulary Expansion
  const expandedSet = new Set<string>();
  for (const d of dimensions) {
    expandedSet.add(d);
  }

  const conceptKeys = Object.keys(MARKETPLACE_CONCEPT_SYNONYMS);

  // Check multi-word concept matches first
  for (const key of conceptKeys) {
    if (unicodeClean.includes(key)) {
      expandedSet.add(key);
      for (const exp of MARKETPLACE_CONCEPT_SYNONYMS[key]) {
        expandedSet.add(exp);
      }
    }
  }

  // Check per-token exact and typo-tolerant matches against vocabulary
  for (const tok of tokens) {
    if (MARKETPLACE_CONCEPT_SYNONYMS[tok]) {
      for (const exp of MARKETPLACE_CONCEPT_SYNONYMS[tok]) {
        expandedSet.add(exp);
      }
      continue;
    }

    // Typo tolerance: if token >= 4 chars is within edit distance 1 (or 2 for >= 7 chars) of a known concept key
    if (tok.length >= 4 && !/^\d/.test(tok)) {
      const maxDist = tok.length >= 7 ? 2 : 1;
      for (const key of conceptKeys) {
        if (key.includes(' ')) {
          const keyWords = key.split(' ');
          if (keyWords.some((kw) => kw.length >= 4 && editDistance(tok, kw) <= 1)) {
            expandedSet.add(key);
            for (const exp of MARKETPLACE_CONCEPT_SYNONYMS[key]) {
              expandedSet.add(exp);
            }
          }
        } else if (Math.abs(key.length - tok.length) <= maxDist && editDistance(tok, key) <= maxDist) {
          expandedSet.add(key);
          for (const exp of MARKETPLACE_CONCEPT_SYNONYMS[key]) {
            expandedSet.add(exp);
          }
        }
      }
    }
  }

  const expandedTerms = Array.from(expandedSet);
  const expandedQuery = [cleanedQuery, ...expandedTerms.slice(0, 12)].filter(Boolean).join(' ').trim();

  return {
    raw,
    normalized: unicodeClean,
    cleanedQuery,
    tokens,
    dimensions,
    canonicalDimension,
    expandedTerms,
    expandedQuery,
    inferredLocation,
    hasMeasurement: dimensions.length > 0,
  };
}
