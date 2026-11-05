const CURRENCY_SYMBOLS: Record<string, string> = { NGN: "₦", CNY: "¥", USD: "$", EUR: "€", GBP: "£", GHS: "₵", KES: "KSh" };

/** Currency-aware money display. ISO 4217 code required; never assumes one currency. */
export function formatMoney(value: number | string | null | undefined, currency: string): string {
  if (value === null || value === undefined || value === "") return "Price on request";
  const n = typeof value === "string" ? Number(value) : value;
  if (!Number.isFinite(n)) return "Price on request";
  const symbol = CURRENCY_SYMBOLS[currency] ?? currency + " ";
  return symbol + n.toLocaleString("en", { maximumFractionDigits: 2 });
}

export function formatNaira(value: number | string | null | undefined): string {
  if (value === null || value === undefined || value === "") return "Price on request";
  const n = typeof value === "string" ? Number(value) : value;
  if (!Number.isFinite(n)) return "Price on request";
  return "₦" + n.toLocaleString("en-NG", { maximumFractionDigits: 0 });
}

export function priceLabel(l: {
  amount: number | string | null;
  currency_code: string;
  price_unit?: string | null;
  is_starting_price?: boolean | null;
}): string {
  const base = formatMoney(l.amount, l.currency_code);
  if (l.amount === null || l.amount === undefined) return base;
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
  const hasAvatar = Boolean(store.avatar?.storage_path);
  const hasContact = Boolean(seller?.whatsapp_e164 && seller.whatsapp_e164.trim());
  return hasName && hasBio && hasLocation && hasAvatar && hasContact;
}
