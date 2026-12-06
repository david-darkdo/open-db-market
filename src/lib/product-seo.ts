import { formatMoney, priceLabel } from "./format";
import { SITE_NAME, cleanText } from "./seo";

export type ProductSeoInput = {
  title: string;
  description?: string | null;
  amount: number | string | null | undefined;
  currencyCode: string | null | undefined;
  priceUnit?: string | null;
  isStartingPrice?: boolean | null;
  city?: string | null;
  metroCity?: string | null;
  region?: string | null;
  countryName?: string | null;
  countryCode?: string | null;
  locality?: string | null;
  categoryName?: string | null;
  subcategoryName?: string | null;
  sellerName?: string | null;
  specs?: Array<{ label: string; value: string }>;
};

export type ProductSeoOutput = {
  title: string;
  description: string;
  ogTitle: string;
  ogDescription: string;
  twitterTitle: string;
  twitterDescription: string;
  primaryLocationLabel: string | null;
  formattedPrice: string | null;
};

function escapeRegExp(str: string): string {
  return str.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function normalizeWhitespace(s: string | null | undefined): string {
  return (s ?? "").replace(/\s+/g, " ").trim();
}

function containsWholePhrase(haystack: string, needle: string): boolean {
  if (!needle) return false;
  const re = new RegExp(`(^|[^a-z0-9])${escapeRegExp(needle)}([^a-z0-9]|$)`, "i");
  return re.test(haystack);
}

/**
 * Resolve the primary SEO display location for a product.
 * - For a district with a verified metro (e.g. Dei-Dei under Abuja), prefers metro ("Abuja")
 *   for concise search-intent SEO titles while preserving district detail in descriptions and cards.
 * - Falls back gracefully across city -> metro -> region -> country.
 */
function resolveSeoLocations(input: ProductSeoInput): {
  titleLocation: string | null;
  fullLocation: string | null;
} {
  const city = normalizeWhitespace(input.city);
  const metro = normalizeWhitespace(input.metroCity);
  const region = normalizeWhitespace(input.region);
  const country = normalizeWhitespace(input.countryName);
  const locality = normalizeWhitespace(input.locality);

  const titleLocation = metro || city || region || country || null;

  const fullParts: string[] = [];
  const push = (val: string) => {
    if (!val) return;
    if (fullParts.some((p) => p.toLowerCase() === val.toLowerCase())) return;
    fullParts.push(val);
  };
  push(locality);
  push(city);
  push(metro);
  if (fullParts.length < 2) push(region);
  if (fullParts.length < 2) push(country);

  return {
    titleLocation,
    fullLocation: fullParts.length > 0 ? fullParts.slice(0, 3).join(", ") : null,
  };
}

function formatValidPrice(input: ProductSeoInput): string | null {
  if (input.amount === null || input.amount === undefined || input.amount === "") return null;
  const n = typeof input.amount === "string" ? Number(input.amount) : input.amount;
  if (!Number.isFinite(n) || n <= 0) return null;

  const money = formatMoney(n, input.currencyCode);
  if (money === "Price on request") return null;
  return input.isStartingPrice ? `From ${money}` : money;
}

/**
 * Smart non-destructive title budgeting (Section 7).
 * Never truncates mid-price, mid-location, or cuts a product title into a misleading fragment.
 * Uses progressive simplification:
 *   1. Full form: `{Product} Price in {Location} – {Price} | Zitro Market`
 *   2. If > 92 chars and product already long: drop `"Price "` word if price is present,
 *      keeping `{Product} in {Location} – {Price} | Zitro Market`
 *   3. Only trim product title at a word boundary if still > 105 chars, keeping >= 32 chars of product identity.
 */
function assembleSmartTitle(opts: {
  rawTitle: string;
  location: string | null;
  price: string | null;
  hasPricePhraseInTitle: boolean;
  hasPriceValueInTitle: boolean;
  hasLocationInTitle: boolean;
}): string {
  const brandSuffix = ` | ${SITE_NAME}`;
  let coreTitle = opts.rawTitle;
  // Strip trailing redundant separators like "-", "|", ":"
  coreTitle = coreTitle.replace(/[\s\-–—|:]+$/, "").trim() || "Product";

  const includePriceWord = Boolean(opts.price) && !opts.hasPricePhraseInTitle && !opts.hasPriceValueInTitle;
  const includePriceSegment = Boolean(opts.price) && !opts.hasPriceValueInTitle;
  const includeLocationSegment = Boolean(opts.location) && !opts.hasLocationInTitle;

  const build = (productPart: string, usePriceWord: boolean): string => {
    let head = productPart;
    if (includeLocationSegment && opts.location) {
      head = usePriceWord
        ? `${head} Price in ${opts.location}`
        : `${head} in ${opts.location}`;
    } else if (usePriceWord) {
      head = `${head} Price`;
    }

    if (includePriceSegment && opts.price) {
      head = `${head} – ${opts.price}`;
    }
    return `${head}${brandSuffix}`;
  };

  let candidate = build(coreTitle, includePriceWord);
  if (candidate.length <= 92) return candidate;

  // Step 1: Simplify by omitting redundant word "Price" while preserving exact product, location & price
  if (includePriceWord) {
    const simplified = build(coreTitle, false);
    if (simplified.length <= 96) return simplified;
    candidate = simplified;
  }

  // Step 2: Only if product title itself is excessively long (> 105 total), trim product part cleanly at word boundary
  if (candidate.length > 105) {
    const overhead = candidate.length - coreTitle.length;
    const budget = Math.max(32, 105 - overhead);
    if (coreTitle.length > budget) {
      const trimmedProduct = cleanText(coreTitle, budget).replace(/…$/, "").trimEnd();
      return build(trimmedProduct, false);
    }
  }

  return candidate;
}

/**
 * Deterministic automatic Product SEO metadata formatter.
 * Never mutates stored listing titles, slugs, URLs, or descriptions.
 * Descriptions are derived strictly from real listing data (zero fabricated claims).
 */
export function formatProductSeo(input: ProductSeoInput): ProductSeoOutput {
  const rawTitle = normalizeWhitespace(input.title) || "Product";
  const { titleLocation, fullLocation } = resolveSeoLocations(input);
  const formattedPrice = formatValidPrice(input);

  const hasLocationInTitle = Boolean(
    (titleLocation && containsWholePhrase(rawTitle, titleLocation)) ||
      (input.city && containsWholePhrase(rawTitle, normalizeWhitespace(input.city))),
  );

  const hasPricePhraseInTitle = /\bprices?\b/i.test(rawTitle);
  const plainMoney =
    input.amount !== null && input.amount !== undefined && Number(input.amount) > 0
      ? formatMoney(input.amount, input.currencyCode)
      : null;
  const hasPriceValueInTitle = Boolean(
    plainMoney && plainMoney !== "Price on request" && rawTitle.toLowerCase().includes(plainMoney.toLowerCase()),
  );

  const seoTitle = assembleSmartTitle({
    rawTitle,
    location: titleLocation,
    price: formattedPrice,
    hasPricePhraseInTitle,
    hasPriceValueInTitle,
    hasLocationInTitle,
  });

  // Build truthful, real-data meta description (120–160 chars target)
  const descParts: string[] = [];
  const fullPriceWithUnit =
    formattedPrice
      ? priceLabel({
          amount: input.amount ?? null,
          currency_code: input.currencyCode ?? "",
          price_unit: input.priceUnit,
          is_starting_price: input.isStartingPrice,
        })
      : null;

  const lead = [
    rawTitle,
    fullLocation ? `in ${fullLocation}` : null,
    fullPriceWithUnit ? `(${fullPriceWithUnit})` : null,
  ]
    .filter(Boolean)
    .join(" ");
  descParts.push(`${lead}.`);

  const rawDesc = normalizeWhitespace(input.description);
  if (rawDesc.length >= 30) {
    descParts.push(rawDesc);
  } else {
    const taxonomyLabel = input.subcategoryName || input.categoryName;
    const contextBits: string[] = [];
    if (taxonomyLabel) contextBits.push(`Listed under ${taxonomyLabel}`);
    if (input.sellerName) contextBits.push(`by ${normalizeWhitespace(input.sellerName)}`);
    if (contextBits.length > 0) descParts.push(`${contextBits.join(" ")}.`);

    const specsSummary = (input.specs ?? [])
      .filter((s) => s.label && s.value)
      .slice(0, 3)
      .map((s) => `${s.label}: ${s.value}`)
      .join(", ");
    if (specsSummary) descParts.push(`${specsSummary}.`);
    if (rawDesc) descParts.push(rawDesc);
    descParts.push(`View details and enquire directly on ${SITE_NAME}.`);
  }

  const description = cleanText(descParts.join(" "), 160);

  return {
    title: seoTitle,
    description,
    ogTitle: seoTitle,
    ogDescription: description,
    twitterTitle: seoTitle,
    twitterDescription: description,
    primaryLocationLabel: fullLocation,
    formattedPrice,
  };
}
