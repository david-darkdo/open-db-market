import type { NormalizedSearchQuery, ParsedSearchLocationHint } from './types';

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
  lavatory: ['toilet', 'water closet', 'wc', 'wash basin', 'wash hand basin', 'sanitary ware'],
  bidet: ['shattaf', 'bidet sprayer', 'smart toilet', 'toilet', 'water closet'],
  shattaf: ['bidet sprayer', 'toilet spray', 'hand spray', 'bidet'],
  basin: ['wash hand basin', 'washbasin', 'wash basin', 'countertop basin', 'pedestal basin', 'vanity basin'],
  basins: ['basin', 'wash hand basin', 'washbasin', 'wash basin', 'countertop basin', 'pedestal basin'],
  washbasin: ['wash basin', 'wash hand basin', 'basin', 'countertop basin', 'pedestal basin', 'vanity basin'],
  'wash hand basin': ['wash basin', 'hand basin', 'bathroom sink', 'ceramic basin', 'washbasin', 'basin', 'countertop basin', 'pedestal basin', 'vanity basin'],
  'wash basin': ['wash hand basin', 'washbasin', 'hand basin', 'bathroom sink', 'ceramic basin', 'basin'],
  vanity: ['vanity basin', 'cabinet basin', 'wash basin', 'bathroom cabinet', 'countertop basin'],
  pedestal: ['pedestal basin', 'wash hand basin', 'wash basin', 'standing basin'],
  sink: ['kitchen sink', 'workstation sink', 'nano sink', 'double bowl sink', 'single bowl sink'],
  sinks: ['sink', 'kitchen sink', 'workstation sink', 'nano sink', 'double bowl sink'],
  'kitchen sink': ['sink', 'workstation sink', 'nano sink', 'double bowl sink', 'single bowl sink', 'stainless sink'],
  faucet: ['tap', 'mixer', 'water tap', 'pillar tap', 'kitchen mixer', 'basin mixer'],
  tap: ['faucet', 'mixer', 'water tap', 'pillar tap', 'basin mixer'],
  mixer: ['faucet', 'tap', 'basin mixer', 'kitchen mixer', 'shower mixer'],
  jacuzzi: ['whirlpool bathtub', 'spa bath', 'freestanding bathtub', 'bathtub'],
  bathtub: ['freestanding tub', 'jacuzzi', 'whirlpool bath', 'soaking tub'],
  tile: ['tiles', 'floor tile', 'wall tile', 'porcelain tile', 'ceramic tile', 'vitrified tile'],
  tiles: ['tile', 'floor tiles', 'wall tiles', 'porcelain tile', 'ceramic tile', 'vitrified tile'],
  porcelain: ['tile', 'tiles', 'vitrified', 'ceramic', 'glazed', 'floor tile'],
  ceramic: ['tile', 'tiles', 'porcelain', 'wall tile', 'floor tile', 'glazed'],
  vitrified: ['porcelain', 'tile', 'tiles', 'floor tile', 'polished tile'],
  marble: ['marble slab', 'carrara', 'calacatta', 'granite slab', 'onyx'],
  granite: ['granite slab', 'marble slab', 'stone countertop', 'granite tile'],
  door: ['doors', 'security door', 'pivot door', 'wooden door', 'flush door', 'steel door', 'armored door', 'turkey door'],
  doors: ['door', 'security door', 'pivot door', 'wooden door', 'flush door', 'steel door', 'armored door', 'turkey door'],
  'turkey door': ['security door', 'armored door', 'turkish security door', 'steel door', 'bulletproof door'],
  'turkish door': ['security door', 'turkey door', 'turkish security door', 'armored door', 'steel door'],
  'turkish security door': ['security door', 'turkey door', 'armored door', 'steel door', 'bulletproof door'],
  'security door': ['armored door', 'armoured door', 'steel door', 'turkey door', 'israeli security door', 'cast door'],
  'armored door': ['armoured door', 'security door', 'steel door', 'turkey door', 'bulletproof door'],
  'armoured door': ['armored door', 'security door', 'steel door', 'turkey door', 'bulletproof door'],
  'cast door': ['caster security door', 'cast aluminum door', 'israeli security door', 'security door'],
  'caster door': ['cast door', 'cast aluminum door', 'security door'],
  'israeli door': ['israeli security door', 'israel door', 'armored door', 'cast door'],
  'pivot door': ['architectural pivot door', 'luxury entrance door', 'double pivot door'],
  'interior door': ['room door', 'wooden door', 'wpc door', 'flush door', 'panel door', 'mdf door'],
  'room door': ['interior door', 'wooden door', 'wpc door', 'flush door', 'panel door'],
  'flush door': ['interior door', 'wooden door', 'wpc door', 'room door', 'mdf door', 'hdf door'],
  wpc: ['wood plastic composite', 'waterproof door', 'interior door', 'flush door', 'fluted panel'],
  pop: ['plaster of paris', 'gypsum', 'pop ceiling', 'suspended ceiling', 'cornice', 'screeding'],
  'tile gum': ['tile adhesive', 'tile cement', 'ceramic adhesive', 'tile grout'],
  metrotile: ['stone coated roof', 'gerard roof', 'stone coated metal tile', 'shingle roof'],
  aluzinc: ['galvalume', 'galvanized roofing sheet', 'longspan sheet', 'corrugated roof'],
  longspan: ['aluminium roofing sheet', 'aluminum longspan', 'step tile', 'roofing coil'],
  rebar: ['iron rod', 'tmt bar', 'reinforcement bar', 'deformed bar', 'steel bar'],
  'iron rod': ['tmt deformed rebar', 'reinforcement bar', 'rebar', 'steel rod'],
  'stainless handrail': ['staircase railing', 'glass balustrade', 'stainless pipe', 'staircase pipe'],
  sandcrete: ['hollow block', '9 inch block', '6 inch block', 'cement block'],
  settee: ['sofa', 'couch', 'sectional sofa', 'living room sofa', 'l shaped sofa'],
  couch: ['sofa', 'settee', 'sectional', 'lounge chair'],
  'center table': ['coffee table', 'centre table', 'living room table'],
  'centre table': ['coffee table', 'center table', 'living room table'],
  orthopaedic: ['orthopedic', 'orthopaedic mattress', 'high density foam', 'memory foam mattress'],
  orthopedic: ['orthopaedic', 'orthopaedic mattress', 'memory foam mattress', 'pocket spring'],
  duvet: ['comforter', 'quilt', 'bedspread', 'duvet cover'],
  'uv marble': ['marble sheet', 'pvc marble', 'carbon slate', 'decorative wall panel'],
  'carbon slate': ['bamboo charcoal board', 'uv marble sheet', 'decorative wall panel'],
  'fluted panel': ['wpc wall panel', 'wood slat panel', 'acoustic slat wall', 'pvc wall panel'],
  senator: ['senator wear', 'kaftan', 'caftan', 'tailored native suit', 'nigerian native attire'],
  kaftan: ['senator wear', 'caftan', 'mens native wear', 'agbada'],
  agbada: ['grand agbada', 'babanriga', '3 piece native wear', 'kaftan'],
  bubu: ['boubou gown', 'iro and buba', 'ankara gown', 'kaftan dress'],
  'aso oke': ['aso-oke', 'ashoke', 'handwoven native textile', 'gele', 'fila cap'],
  ashoke: ['aso oke', 'aso-oke', 'gele', 'ipele', 'fila'],
  gele: ['auto gele', 'pre-tied headtie', 'aso oke headtie', 'bridal headgear'],
  ankara: ['african wax print', 'hollandais', 'vlisco', 'cotton wax fabric'],
  'bone straight': ['virgin human hair', 'super double drawn', 'straight human hair wig'],
  'pam slippers': ['palm slippers', 'leather slides', 'mens leather slippers', 'babouche'],
  tokunbo: ['uk used', 'foreign used', 'london used', 'refurbished'],
  'uk used': ['foreign used', 'london used', 'tokunbo', 'certified pre owned'],
  'home titer': ['home theatre', 'home theater', 'soundbar', 'bluetooth speaker', 'surround sound'],
  'home theatre': ['home theater', 'home titer', 'soundbar', 'surround speaker system'],
  airpods: ['earbuds', 'tws earbuds', 'wireless earphones', 'bluetooth earbuds'],
  earpods: ['earbuds', 'airpods', 'tws wireless earbuds', 'bluetooth earphones'],
  mifi: ['pocket wifi', '4g router', '5g modem', 'portable modem'],
  starlink: ['satellite internet kit', 'starlink router', 'broadband kit'],
  'power station': ['portable lithium power station', 'solar generator', 'ecoflow', 'bluetti'],
  'mini ups': ['router ups', 'dc backup battery', 'wifi backup ups'],
  stabilizer: ['automatic voltage regulator', 'avr stabilizer', 'surge protector'],
  'deep freezer': ['chest freezer', 'upright freezer', 'commercial freezer'],
  'rechargeable fan': ['solar fan', 'ac dc standing fan', 'battery fan'],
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

export interface KnownLocationDef {
  key: string;
  countryCode: string;
  countryName: string;
  stateName?: string;
  cityName?: string;
}

export const KNOWN_LOCATION_DEFINITIONS: KnownLocationDef[] = [
  // International Sovereign Countries
  { key: 'china', countryCode: 'CN', countryName: 'China' },
  { key: 'germany', countryCode: 'DE', countryName: 'Germany' },
  { key: 'united arab emirates', countryCode: 'AE', countryName: 'United Arab Emirates' },
  { key: 'uae', countryCode: 'AE', countryName: 'United Arab Emirates' },
  { key: 'turkey', countryCode: 'TR', countryName: 'Turkey' },
  { key: 'turkiye', countryCode: 'TR', countryName: 'Turkey' },
  { key: 'south africa', countryCode: 'ZA', countryName: 'South Africa' },
  { key: 'france', countryCode: 'FR', countryName: 'France' },
  { key: 'canada', countryCode: 'CA', countryName: 'Canada' },
  { key: 'united kingdom', countryCode: 'GB', countryName: 'United Kingdom' },
  { key: 'uk', countryCode: 'GB', countryName: 'United Kingdom' },
  { key: 'united states', countryCode: 'US', countryName: 'United States' },
  { key: 'usa', countryCode: 'US', countryName: 'United States' },
  { key: 'ghana', countryCode: 'GH', countryName: 'Ghana' },
  { key: 'kenya', countryCode: 'KE', countryName: 'Kenya' },
  { key: 'nigeria', countryCode: 'NG', countryName: 'Nigeria' },
  { key: 'italy', countryCode: 'IT', countryName: 'Italy' },
  { key: 'spain', countryCode: 'ES', countryName: 'Spain' },
  { key: 'india', countryCode: 'IN', countryName: 'India' },

  // International Commercial Cities (from migration 0056)
  { key: 'berlin', countryCode: 'DE', countryName: 'Germany', stateName: 'Berlin', cityName: 'Berlin' },
  { key: 'munich', countryCode: 'DE', countryName: 'Germany', stateName: 'Bavaria', cityName: 'Munich' },
  { key: 'frankfurt', countryCode: 'DE', countryName: 'Germany', stateName: 'Hesse', cityName: 'Frankfurt' },
  { key: 'cologne', countryCode: 'DE', countryName: 'Germany', stateName: 'North Rhine-Westphalia', cityName: 'Cologne' },
  { key: 'hamburg', countryCode: 'DE', countryName: 'Germany', stateName: 'Hamburg', cityName: 'Hamburg' },
  { key: 'dusseldorf', countryCode: 'DE', countryName: 'Germany', stateName: 'North Rhine-Westphalia', cityName: 'Dusseldorf' },

  { key: 'dubai', countryCode: 'AE', countryName: 'United Arab Emirates', stateName: 'Dubai', cityName: 'Dubai' },
  { key: 'abu dhabi', countryCode: 'AE', countryName: 'United Arab Emirates', stateName: 'Abu Dhabi', cityName: 'Abu Dhabi' },
  { key: 'sharjah', countryCode: 'AE', countryName: 'United Arab Emirates', stateName: 'Sharjah', cityName: 'Sharjah' },

  { key: 'istanbul', countryCode: 'TR', countryName: 'Turkey', stateName: 'Istanbul', cityName: 'Istanbul' },
  { key: 'ankara', countryCode: 'TR', countryName: 'Turkey', stateName: 'Ankara', cityName: 'Ankara' },
  { key: 'izmir', countryCode: 'TR', countryName: 'Turkey', stateName: 'Izmir', cityName: 'Izmir' },

  { key: 'johannesburg', countryCode: 'ZA', countryName: 'South Africa', stateName: 'Gauteng', cityName: 'Johannesburg' },
  { key: 'pretoria', countryCode: 'ZA', countryName: 'South Africa', stateName: 'Gauteng', cityName: 'Pretoria' },
  { key: 'cape town', countryCode: 'ZA', countryName: 'South Africa', stateName: 'Western Cape', cityName: 'Cape Town' },
  { key: 'durban', countryCode: 'ZA', countryName: 'South Africa', stateName: 'KwaZulu-Natal', cityName: 'Durban' },

  { key: 'paris', countryCode: 'FR', countryName: 'France', stateName: 'Ile-de-France', cityName: 'Paris' },
  { key: 'lyon', countryCode: 'FR', countryName: 'France', stateName: 'Auvergne-Rhone-Alpes', cityName: 'Lyon' },
  { key: 'marseille', countryCode: 'FR', countryName: 'France', stateName: 'Provence-Alpes-Cote d Azur', cityName: 'Marseille' },

  { key: 'toronto', countryCode: 'CA', countryName: 'Canada', stateName: 'Ontario', cityName: 'Toronto' },
  { key: 'vancouver', countryCode: 'CA', countryName: 'Canada', stateName: 'British Columbia', cityName: 'Vancouver' },
  { key: 'montreal', countryCode: 'CA', countryName: 'Canada', stateName: 'Quebec', cityName: 'Montreal' },

  { key: 'london', countryCode: 'GB', countryName: 'United Kingdom', stateName: 'England', cityName: 'London' },
  { key: 'guangzhou', countryCode: 'CN', countryName: 'China', stateName: 'Guangdong', cityName: 'Guangzhou' },
  { key: 'shenzhen', countryCode: 'CN', countryName: 'China', stateName: 'Guangdong', cityName: 'Shenzhen' },
  { key: 'shanghai', countryCode: 'CN', countryName: 'China', stateName: 'Shanghai', cityName: 'Shanghai' },
  { key: 'foshan', countryCode: 'CN', countryName: 'China', stateName: 'Guangdong', cityName: 'Foshan' },
  { key: 'yiwu', countryCode: 'CN', countryName: 'China', stateName: 'Zhejiang', cityName: 'Yiwu' },

  // Nigeria Cities & Districts
  { key: 'abuja', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },
  { key: 'fct', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },
  { key: 'dei-dei', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Dei-Dei' },
  { key: 'deidei', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Dei-Dei' },
  { key: 'dei dei', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Dei-Dei' },
  { key: 'wuse', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },
  { key: 'gwarinpa', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },
  { key: 'maitama', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },
  { key: 'garki', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },
  { key: 'kubwa', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },
  { key: 'lugbe', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },
  { key: 'jabi', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },
  { key: 'utako', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },
  { key: 'asokoro', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Federal Capital Territory', cityName: 'Abuja' },

  { key: 'lagos', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Lagos', cityName: 'Lagos' },
  { key: 'ikeja', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Lagos', cityName: 'Ikeja' },
  { key: 'lekki', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Lagos', cityName: 'Lekki' },
  { key: 'victoria island', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Lagos', cityName: 'Victoria Island' },
  { key: 'surulere', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Lagos', cityName: 'Surulere' },
  { key: 'alaba', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Lagos', cityName: 'Alaba' },
  { key: 'trade fair', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Lagos', cityName: 'Trade Fair' },
  { key: 'yaba', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Lagos', cityName: 'Yaba' },

  { key: 'port harcourt', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Rivers', cityName: 'Port Harcourt' },
  { key: 'kano', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Kano', cityName: 'Kano' },
  { key: 'ibadan', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Oyo', cityName: 'Ibadan' },
  { key: 'enugu', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Enugu', cityName: 'Enugu' },
  { key: 'aba', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Abia', cityName: 'Aba' },
  { key: 'onitsha', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Anambra', cityName: 'Onitsha' },
  { key: 'owerri', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Imo', cityName: 'Owerri' },
  { key: 'asaba', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Delta', cityName: 'Asaba' },
  { key: 'warri', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Delta', cityName: 'Warri' },
  { key: 'benin', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Edo', cityName: 'Benin City' },
  { key: 'benin city', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Edo', cityName: 'Benin City' },
  { key: 'uyo', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Akwa Ibom', cityName: 'Uyo' },
  { key: 'calabar', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Cross River', cityName: 'Calabar' },
  { key: 'jos', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Plateau', cityName: 'Jos' },
  { key: 'kaduna', countryCode: 'NG', countryName: 'Nigeria', stateName: 'Kaduna', cityName: 'Kaduna' },
];

const KNOWN_LOCATIONS = KNOWN_LOCATION_DEFINITIONS.map((def) => def.key);

export const SERVICE_INTENT_KEYWORDS = new Set([
  'plumber', 'plumbing', 'electrician', 'electrical', 'painter', 'painting',
  'carpenter', 'carpentry', 'tiler', 'tiling', 'installer', 'installation',
  'repair', 'repairing', 'mechanic', 'welder', 'welding', 'builder',
  'mason', 'masonry', 'contractor', 'ac repair', 'air conditioning repair',
  'cleaning', 'cleaner', 'interior design', 'interior designer', 'decorating',
  'solar installer', 'solar installation', 'cctv installation', 'service', 'services'
]);

export const PROVIDER_INTENT_KEYWORDS = new Set([
  'provider', 'providers', 'artisan', 'artisans', 'technician', 'technicians',
  'handyman', 'handymen', 'specialist', 'specialists', 'engineer', 'engineers',
  'expert', 'experts', 'consultant', 'consultants'
]);

export const SHOWROOM_INTENT_KEYWORDS = new Set([
  'showroom', 'showrooms', 'store', 'stores', 'shop', 'shops',
  'depot', 'depots', 'warehouse', 'warehouses', 'distributor', 'distributors',
  'supplier', 'suppliers', 'wholesaler', 'wholesalers', 'merchant', 'merchants',
  'dealer', 'dealers', 'oniks', 'solidas'
]);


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
      parsedLocationHint: null,
      inferredEntityTab: null,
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
  const { dimensions, canonicalDimension, normalizedText: dimParsedText } = parseContextualMeasurements(unicodeClean);

  // Detect explicit location mentions (e.g. "electric motorcycle in china", "tiles in abuja", "sink dei-dei")
  let inferredLocation: string | null = null;
  let parsedLocationHint: ParsedSearchLocationHint | null = null;
  let textWithoutLocation = dimParsedText;

  // Sort definitions longest first so "trade fair" matches before "fair", "abu dhabi" before "abu"
  const sortedLocationDefs = [...KNOWN_LOCATION_DEFINITIONS].sort((a, b) => b.key.length - a.key.length);

  // Pass 1: Explicit prepositional location ("in abuja", "near maitama", "from china") takes precedence
  for (const loc of sortedLocationDefs) {
    const escaped = loc.key.replace(/[-/\\^$*+?.()|[\]{}]/g, '\\$&');
    const prepRegex = new RegExp(`\\b(?:in|at|near|around|from|to)\\s+${escaped}\\b`, 'i');
    if (prepRegex.test(textWithoutLocation)) {
      parsedLocationHint = {
        matchedText: loc.key,
        countryCode: loc.countryCode,
        countryName: loc.countryName,
        stateName: loc.stateName,
        cityName: loc.cityName,
      };
      inferredLocation = loc.cityName || loc.countryName;
      textWithoutLocation = textWithoutLocation.replace(prepRegex, ' ').replace(/\s+/g, ' ').trim();
      break;
    }
  }

  // Pass 2: Direct location fallback when no prepositional location matched (ignore product-style modifiers like "turkey door")
  if (!parsedLocationHint) {
    for (const loc of sortedLocationDefs) {
      const escaped = loc.key.replace(/[-/\\^$*+?.()|[\]{}]/g, '\\$&');
      const directRegex = new RegExp(`\\b${escaped}\\b`, 'i');
      const productModifierRegex = new RegExp(`\\b${escaped}\\s+(?:door|doors|lock|locks|marble|granite|tile|tiles)\\b`, 'i');
      if (directRegex.test(textWithoutLocation) && !productModifierRegex.test(textWithoutLocation)) {
        parsedLocationHint = {
          matchedText: loc.key,
          countryCode: loc.countryCode,
          countryName: loc.countryName,
          stateName: loc.stateName,
          cityName: loc.cityName,
        };
        inferredLocation = loc.cityName || loc.countryName;
        const endRegex = new RegExp(`\\s+${escaped}$`, 'i');
        if (endRegex.test(textWithoutLocation)) {
          textWithoutLocation = textWithoutLocation.replace(endRegex, '').trim();
        }
        break;
      }
    }
  }

  // Remove conversational filler words while preserving dimensions and meaningful tokens
  const rawTokens = (textWithoutLocation || dimParsedText)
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
  const cleanedQuery = rawTokens.join(' ') || textWithoutLocation || unicodeClean;

  // Infer entity search tab intent (e.g. "plumber in maitama" -> 'services', "oniks showroom" -> 'showrooms')
  let inferredEntityTab: 'products' | 'services' | 'providers' | 'showrooms' | null = null;
  const wordsInClean = unicodeClean.split(/\s+/);
  if (wordsInClean.some((w) => SHOWROOM_INTENT_KEYWORDS.has(w))) {
    inferredEntityTab = 'showrooms';
  } else if (wordsInClean.some((w) => PROVIDER_INTENT_KEYWORDS.has(w))) {
    inferredEntityTab = 'providers';
  } else if (
    wordsInClean.some((w) => SERVICE_INTENT_KEYWORDS.has(w)) ||
    [...SERVICE_INTENT_KEYWORDS].some((kw) => kw.includes(' ') && unicodeClean.includes(kw))
  ) {
    inferredEntityTab = 'services';
  }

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
    parsedLocationHint,
    inferredEntityTab,
    hasMeasurement: dimensions.length > 0,
  };
}
