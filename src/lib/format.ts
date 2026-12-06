export type CurrencyMeta = {
  code: string;
  symbol: string;
  decimals: number;
  locale: string;
};

/**
 * Authoritative ISO-4217 currency metadata mirrored from public.currencies.
 * Zero-decimal currencies (JPY, KRW, VND, XOF, XAF, RWF, UGX, CLP) and
 * three-decimal currencies (KWD, BHD, OMR, JOD, TND) preserve exact precision.
 */
export const ISO_CURRENCY_META: Record<string, CurrencyMeta> = {
  AED: { code: "AED", symbol: "AED ", decimals: 2, locale: "en-AE" },
  ARS: { code: "ARS", symbol: "ARS ", decimals: 2, locale: "es-AR" },
  AUD: { code: "AUD", symbol: "A$", decimals: 2, locale: "en-AU" },
  BDT: { code: "BDT", symbol: "৳", decimals: 2, locale: "en-BD" },
  BHD: { code: "BHD", symbol: "BD ", decimals: 3, locale: "en-BH" },
  BRL: { code: "BRL", symbol: "R$", decimals: 2, locale: "pt-BR" },
  CAD: { code: "CAD", symbol: "CA$", decimals: 2, locale: "en-CA" },
  CHF: { code: "CHF", symbol: "CHF ", decimals: 2, locale: "de-CH" },
  CLP: { code: "CLP", symbol: "CLP ", decimals: 0, locale: "es-CL" },
  CNY: { code: "CNY", symbol: "¥", decimals: 2, locale: "zh-CN" },
  COP: { code: "COP", symbol: "COP ", decimals: 2, locale: "es-CO" },
  CZK: { code: "CZK", symbol: "Kč ", decimals: 2, locale: "cs-CZ" },
  DKK: { code: "DKK", symbol: "kr ", decimals: 2, locale: "da-DK" },
  DZD: { code: "DZD", symbol: "DZD ", decimals: 2, locale: "fr-DZ" },
  EGP: { code: "EGP", symbol: "E£", decimals: 2, locale: "en-EG" },
  ETB: { code: "ETB", symbol: "Br ", decimals: 2, locale: "en-ET" },
  EUR: { code: "EUR", symbol: "€", decimals: 2, locale: "en-IE" },
  GBP: { code: "GBP", symbol: "£", decimals: 2, locale: "en-GB" },
  GHS: { code: "GHS", symbol: "₵", decimals: 2, locale: "en-GH" },
  HKD: { code: "HKD", symbol: "HK$", decimals: 2, locale: "en-HK" },
  HUF: { code: "HUF", symbol: "Ft ", decimals: 2, locale: "hu-HU" },
  IDR: { code: "IDR", symbol: "Rp ", decimals: 2, locale: "id-ID" },
  ILS: { code: "ILS", symbol: "₪", decimals: 2, locale: "he-IL" },
  INR: { code: "INR", symbol: "₹", decimals: 2, locale: "en-IN" },
  JOD: { code: "JOD", symbol: "JD ", decimals: 3, locale: "en-JO" },
  JPY: { code: "JPY", symbol: "¥", decimals: 0, locale: "ja-JP" },
  KES: { code: "KES", symbol: "KSh", decimals: 2, locale: "en-KE" },
  KRW: { code: "KRW", symbol: "₩", decimals: 0, locale: "ko-KR" },
  KWD: { code: "KWD", symbol: "KD ", decimals: 3, locale: "en-KW" },
  MAD: { code: "MAD", symbol: "MAD ", decimals: 2, locale: "fr-MA" },
  MXN: { code: "MXN", symbol: "MX$", decimals: 2, locale: "es-MX" },
  MYR: { code: "MYR", symbol: "RM", decimals: 2, locale: "en-MY" },
  NGN: { code: "NGN", symbol: "₦", decimals: 2, locale: "en-NG" },
  NOK: { code: "NOK", symbol: "kr ", decimals: 2, locale: "nb-NO" },
  NZD: { code: "NZD", symbol: "NZ$", decimals: 2, locale: "en-NZ" },
  OMR: { code: "OMR", symbol: "OMR ", decimals: 3, locale: "en-OM" },
  PHP: { code: "PHP", symbol: "₱", decimals: 2, locale: "en-PH" },
  PKR: { code: "PKR", symbol: "₨", decimals: 2, locale: "en-PK" },
  PLN: { code: "PLN", symbol: "zł ", decimals: 2, locale: "pl-PL" },
  QAR: { code: "QAR", symbol: "QR ", decimals: 2, locale: "en-QA" },
  RON: { code: "RON", symbol: "RON ", decimals: 2, locale: "ro-RO" },
  RWF: { code: "RWF", symbol: "RF ", decimals: 0, locale: "en-RW" },
  SAR: { code: "SAR", symbol: "SAR ", decimals: 2, locale: "en-SA" },
  SEK: { code: "SEK", symbol: "kr ", decimals: 2, locale: "sv-SE" },
  SGD: { code: "SGD", symbol: "S$", decimals: 2, locale: "en-SG" },
  THB: { code: "THB", symbol: "฿", decimals: 2, locale: "th-TH" },
  TND: { code: "TND", symbol: "DT ", decimals: 3, locale: "fr-TN" },
  TRY: { code: "TRY", symbol: "₺", decimals: 2, locale: "tr-TR" },
  TWD: { code: "TWD", symbol: "NT$", decimals: 2, locale: "zh-TW" },
  TZS: { code: "TZS", symbol: "TSh ", decimals: 2, locale: "en-TZ" },
  UGX: { code: "UGX", symbol: "USh ", decimals: 0, locale: "en-UG" },
  USD: { code: "USD", symbol: "$", decimals: 2, locale: "en-US" },
  VND: { code: "VND", symbol: "₫", decimals: 0, locale: "vi-VN" },
  XAF: { code: "XAF", symbol: "FCFA ", decimals: 0, locale: "fr-CM" },
  XOF: { code: "XOF", symbol: "CFA ", decimals: 0, locale: "fr-SN" },
  ZAR: { code: "ZAR", symbol: "ZAR ", decimals: 2, locale: "en-ZA" },
  ZMW: { code: "ZMW", symbol: "ZK ", decimals: 2, locale: "en-ZM" },
};

/**
 * Currency-aware international money display.
 * Always formats using the listing's authoritative ISO-4217 currency code;
 * never infers currency from visitor location.
 */
export function formatMoney(
  value: number | string | null | undefined,
  currency: string | null | undefined,
  opts?: { locale?: string },
): string {
  if (value === null || value === undefined || value === "") return "Price on request";
  const n = typeof value === "string" ? Number(value) : value;
  if (!Number.isFinite(n) || n < 0) return "Price on request";

  const code = (currency ?? "").trim().toUpperCase();
  if (!code) {
    return new Intl.NumberFormat(opts?.locale ?? "en", { maximumFractionDigits: 2 }).format(n);
  }

  const meta = ISO_CURRENCY_META[code];
  if (meta) {
    const isWhole = Math.abs(n - Math.round(n)) < 1e-9;
    const formatted = new Intl.NumberFormat(opts?.locale ?? "en", {
      minimumFractionDigits: isWhole ? 0 : Math.min(2, meta.decimals),
      maximumFractionDigits: meta.decimals,
    }).format(n);
    return `${meta.symbol}${formatted}`;
  }

  // Fallback for valid 3-letter ISO codes outside our static table
  if (/^[A-Z]{3}$/.test(code)) {
    try {
      const isWhole = Math.abs(n - Math.round(n)) < 1e-9;
      return new Intl.NumberFormat(opts?.locale ?? "en", {
        style: "currency",
        currency: code,
        currencyDisplay: "narrowSymbol",
        minimumFractionDigits: isWhole ? 0 : 2,
        maximumFractionDigits: 2,
      }).format(n);
    } catch {
      const formatted = new Intl.NumberFormat(opts?.locale ?? "en", { maximumFractionDigits: 2 }).format(n);
      return `${code} ${formatted}`;
    }
  }

  // Invalid / non-ISO currency code fallback (never crashes)
  const formatted = new Intl.NumberFormat(opts?.locale ?? "en", { maximumFractionDigits: 2 }).format(n);
  return `${code} ${formatted}`;
}

export function formatNaira(value: number | string | null | undefined): string {
  if (value === null || value === undefined || value === "") return "Price on request";
  const n = typeof value === "string" ? Number(value) : value;
  if (!Number.isFinite(n) || n < 0) return "Price on request";
  return "₦" + new Intl.NumberFormat("en-NG", { maximumFractionDigits: 0 }).format(n);
}

export function priceLabel(l: {
  amount: number | string | null;
  currency_code: string | null | undefined;
  price_unit?: string | null;
  is_starting_price?: boolean | null;
}): string {
  const base = formatMoney(l.amount, l.currency_code);
  if (base === "Price on request") return base;
  return `${l.is_starting_price ? "From " : ""}${base}${l.price_unit ? ` / ${l.price_unit}` : ""}`;
}

/** Normalise a Nigerian phone number to E.164 (+234...). Returns null if invalid. */
export function normalizeNgPhone(input: string): string | null {
  const digits = input.replace(/[^\d+]/g, "");
  let d = digits.startsWith("+") ? digits.slice(1) : digits;
  if (d.startsWith("0") && d.length === 11) d = "234" + d.slice(1);
  if (!/^[1-9]\d{7,14}$/.test(d)) return null;
  return "+" + d;
}

export type WaItem = { title: string; quantity: number; url: string; price?: string };

/** Build a wa.me link for one seller group. The phone is always the seller-owned number. */
export function whatsappLink(sellerE164: string, sellerName: string, items: WaItem[]): string {
  const phone = sellerE164.replace(/^\+/, "");
  const lines = [
    `Hello ${sellerName}, I found you on Zitro Market and I'm interested in:`,
    ...items.map((i, idx) => `${idx + 1}. ${i.title} × ${i.quantity}${i.price ? ` (${i.price})` : ""} — ${i.url}`),
    "Is this available?",
  ];
  return `https://wa.me/${phone}?text=${encodeURIComponent(lines.join("\n"))}`;
}

/** size selects a Cloudinary transformation (thumb/card/detail); omit for the default card size. */
export function publicMediaUrl(path: string | null | undefined, size?: "thumb" | "card" | "detail"): string | null {
  if (!path) return null;
  return `/media/${path.split("/").map(encodeURIComponent).join("/")}${size ? `?size=${size}` : ""}`;
}

export const NG_STATES = [
  "Abia","Adamawa","Akwa Ibom","Anambra","Bauchi","Bayelsa","Benue","Borno","Cross River","Delta","Ebonyi","Edo","Ekiti","Enugu","FCT","Gombe","Imo","Jigawa","Kaduna","Kano","Katsina","Kebbi","Kogi","Kwara","Lagos","Nasarawa","Niger","Ogun","Ondo","Osun","Oyo","Plateau","Rivers","Sokoto","Taraba","Yobe","Zamfara",
];

/** International E.164 input; never infers a country calling code. */
export function normalizeInternationalPhone(input: string): string | null {
  const phone = input.replace(/[\s().-]/g, "");
  return /^\+[1-9]\d{7,14}$/.test(phone) ? phone : null;
}

/**
 * Honest business tenure label derived strictly from database timestamps.
 * Never claims "1 year+" unless at least 365 days have elapsed.
 */
export function businessTenureLabel(createdAt?: string | null): string | null {
  if (!createdAt) return null;
  const parsed = new Date(createdAt);
  if (Number.isNaN(parsed.getTime())) return null;
  const diffDays = (Date.now() - parsed.getTime()) / (1000 * 60 * 60 * 24);
  const years = Math.floor(diffDays / 365);
  if (years >= 2) {
    return `${years} years+ on Zitro Market`;
  }
  if (years === 1) {
    return "1 year+ on Zitro Market";
  }
  return `On Zitro Market since ${parsed.getUTCFullYear()}`;
}

export type BusinessProfileChecklistItem = {
  key: 'business_name' | 'business_description' | 'business_category' | 'business_location' | 'business_contact' | 'profile_image' | 'cover_image';
  label: string;
  completed: boolean;
  required: boolean;
};

export type BusinessProfileEvaluation = {
  status: 'complete' | 'needs_attention' | 'incomplete';
  statusLabel: 'Profile complete' | 'Profile needs attention' | 'Profile incomplete';
  completedCount: number;
  totalCount: number;
  items: BusinessProfileChecklistItem[];
};

/**
 * Transparent, field-by-field evaluation of a seller's Business Profile completeness
 * for private Seller Centre display (never shown as a public badge on showrooms).
 */
export function evaluateBusinessProfileCompletion(
  store?: {
    display_name?: string | null;
    bio?: string | null;
    city?: string | null;
    state?: string | null;
    avatar_media_id?: string | null;
    cover_media_id?: string | null;
    avatar?: { storage_path?: string | null } | null;
    cover?: { storage_path?: string | null } | null;
  } | null,
  seller?: {
    whatsapp_e164?: string | null;
    niche_id?: string | null;
    niche?: { name?: string | null } | null;
  } | null
): BusinessProfileEvaluation {
  const hasName = Boolean(store?.display_name && store.display_name.trim().length >= 2);
  const hasBio = Boolean(store?.bio && store.bio.trim().length >= 10);
  const hasCategory = Boolean((seller?.niche_id && seller.niche_id.trim()) || (seller?.niche?.name && seller.niche.name.trim()));
  const hasLocation = Boolean((store?.city && store.city.trim()) || (store?.state && store.state.trim()));
  const hasContact = Boolean(seller?.whatsapp_e164 && seller.whatsapp_e164.trim());
  const hasAvatar = Boolean(store?.avatar_media_id || store?.avatar?.storage_path);
  const hasCover = Boolean(store?.cover_media_id || store?.cover?.storage_path);

  const items: BusinessProfileChecklistItem[] = [
    { key: 'business_name', label: 'Business name', completed: hasName, required: true },
    { key: 'business_description', label: 'Business description', completed: hasBio, required: true },
    { key: 'business_category', label: 'Business category', completed: hasCategory, required: true },
    { key: 'business_location', label: 'Business location', completed: hasLocation, required: true },
    { key: 'business_contact', label: 'Business contact details', completed: hasContact, required: true },
    { key: 'profile_image', label: 'Showroom profile image', completed: hasAvatar, required: false },
    { key: 'cover_image', label: 'Cover image', completed: hasCover, required: false },
  ];

  const completedCount = items.filter((i) => i.completed).length;
  const totalCount = items.length;
  const requiredComplete = items.filter((i) => i.required).every((i) => i.completed);

  if (completedCount === totalCount) {
    return {
      status: 'complete',
      statusLabel: 'Profile complete',
      completedCount,
      totalCount,
      items,
    };
  }

  if (requiredComplete || completedCount >= 5) {
    return {
      status: 'needs_attention',
      statusLabel: 'Profile needs attention',
      completedCount,
      totalCount,
      items,
    };
  }

  return {
    status: 'incomplete',
    statusLabel: 'Profile incomplete',
    completedCount,
    totalCount,
    items,
  };
}

/**
 * Checks whether a seller/provider storefront has completed all essential business profile fields
 * (display name, bio/description, city/state location, profile avatar, and WhatsApp contact).
 */
export function isBusinessProfileComplete(
  store?: {
    display_name?: string | null;
    bio?: string | null;
    city?: string | null;
    state?: string | null;
    avatar_media_id?: string | null;
    avatar?: { storage_path?: string | null } | null;
  } | null,
  seller?: {
    whatsapp_e164?: string | null;
  } | null
): boolean {
  if (!store) return false;
  const hasName = Boolean(store.display_name && store.display_name.trim().length >= 2);
  const hasBio = Boolean(store.bio && store.bio.trim().length >= 10);
  const hasLocation = Boolean((store.city && store.city.trim()) || (store.state && store.state.trim()));
  const hasAvatar = Boolean(store.avatar_media_id || store.avatar?.storage_path);
  const hasContact = Boolean(seller?.whatsapp_e164 && seller.whatsapp_e164.trim());
  return hasName && hasBio && hasLocation && hasAvatar && hasContact;
}
