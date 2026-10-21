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
