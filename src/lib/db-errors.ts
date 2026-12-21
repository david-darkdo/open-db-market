/** Map database guard errors (raised by triggers) to user-facing messages and field keys. */
export type FriendlyError = { message: string; fields: Record<string, string> };

export function parseDbError(err: unknown, attrLabels: Record<string, string> = {}): FriendlyError {
  const raw = (err as { message?: string })?.message ?? String(err);
  const [code = "", ...rest] = raw.split(":");
  const detail = rest.join(":").trim();
  switch (code.trim()) {
    case "MISSING_ATTRIBUTES": {
      const keys = detail.split(",").map((k) => k.trim()).filter(Boolean);
      const fields: Record<string, string> = {};
      keys.forEach((k) => (fields[`attr:${k}`] = "Required to publish"));
      return { message: `Fill in: ${keys.map((k) => attrLabels[k] ?? k).join(", ")}`, fields };
    }
    case "MISSING_PRIMARY_IMAGE":
      return { message: "Add a primary product image before publishing.", fields: { media: "A primary image is required" } };
    case "MISSING_FIELDS":
      return { message: "Add a price before publishing.", fields: { price: "Price is required to publish" } };
    case "PLAN_LIMIT":
      return { message: detail || "Listing visibility or catalogue rule reached. Review your catalogue status.", fields: {} };
    case "FREE_ENTITLEMENT_READONLY":
      return { message: detail || "Dimmed free-plan items cannot be edited until promoted or covered by an active entitlement.", fields: {} };
    case "ENRICHMENT_CATEGORY_THRESHOLD":
      return { message: detail || "Publish at least 6 qualifying items in every active category before activating another category.", fields: { category: "Reach 6 published items in active categories first" } };
    case "ENRICHMENT_SUBCATEGORY_THRESHOLD":
      return { message: detail || "Publish at least 3 qualifying items in each active subcategory under this category before unlocking a 5th subcategory.", fields: { subcategory: "Reach 3 published items per active subcategory first" } };
    case "MEDIA_LIMIT_REACHED":
      return { message: detail || "Media limit reached for this item.", fields: { media: detail || "Media limit reached" } };
    case "BUDGET_TOO_LOW":
      return { message: detail || "Promotion coin budget must cover at least 1 click.", fields: { budget: detail || "Increase coin budget" } };
    case "INSUFFICIENT_COINS":
      return { message: detail || "Not enough available Zitro Coins in your wallet.", fields: { coins: detail || "Top up coins in Wallet" } };
    case "PLAN_MODE_MISMATCH":
      return { message: detail || "Selected subscription plan does not match this account's mode (product vs service).", fields: { plan: "Incompatible plan mode" } };
    case "REASON_REQUIRED":
      return { message: "A reason is required for this administrative action.", fields: { reason: "Reason is required" } };
    case "CATEGORY_OUTSIDE_NICHE":
      return { message: "That category is outside your locked niche.", fields: { category: "Not in your niche" } };
    case "SUBCATEGORY_MISMATCH":
      return { message: "Subcategory doesn't belong to the category.", fields: { subcategory: "Invalid subcategory" } };
    case "INVALID_ATTRIBUTE":
    case "ATTRIBUTE_NOT_APPLICABLE": {
      const key = detail.split(" ")[0] ?? "attribute";
      return { message: `Invalid value for ${attrLabels[key] ?? key}.`, fields: { [`attr:${key}`]: detail } };
    }
    case "SELLER_SUSPENDED":
      return { message: "Your seller account is suspended. Contact support.", fields: {} };
    case "ALREADY_SELLER":
      return { message: "This account already has a seller identity.", fields: {} };
    case "SLUG_TAKEN":
      return { message: "That showroom link is already taken. Try another.", fields: { slug: "Already taken" } };
    case "INVALID_FIELD": {
      const f = detail || "field";
      const msg: Record<string, string> = { slug: "Use 3–60 letters, numbers or dashes.", whatsapp: "Enter a valid WhatsApp number.", display_name: "Name must be 2–80 characters.", location: "City and state are required.", identity: "Choose personal or business." };
      return { message: msg[f] ?? `Check ${f}.`, fields: { [f]: msg[f] ?? "Invalid" } };
    }
    case "PUBLISH_REQUIRES_DRAFT":
      return { message: "Save as a draft first, then publish.", fields: {} };
    case "INVALID_COUNTRY":
      return { message: "Choose a supported country.", fields: { location: "Choose a supported country." } };
    case "INVALID_REGION":
      return { message: "Choose a valid state or region.", fields: { location: "Choose a valid state or region." } };
    case "INVALID_CITY":
      return { message: "Choose a valid city.", fields: { location: "Choose a valid city." } };
    case "REGION_COUNTRY_MISMATCH":
      return { message: "Selected state or region does not belong to the chosen country.", fields: { location: "State or region does not match country." } };
    case "CITY_REGION_MISMATCH":
      return { message: "Selected city does not belong to the chosen state or region.", fields: { location: "City does not match state or region." } };
    case "CITY_COUNTRY_MISMATCH":
      return { message: "Selected city does not belong to the chosen country.", fields: { location: "City does not match country." } };
    case "WEBSITE_URL_TOO_LONG":
      return { message: "Website URL must be 300 characters or fewer.", fields: { websiteUrl: "Maximum 300 characters." } };
    case "INVALID_WEBSITE_URL":
      return { message: "Enter a valid website URL using http:// or https://.", fields: { websiteUrl: "Invalid website URL." } };
    case "SOCIAL_URL_TOO_LONG":
      return { message: "Social media URL must be 300 characters or fewer.", fields: { socialUrl: "Maximum 300 characters." } };
    case "SOCIAL_PLATFORM_REQUIRED":
      return { message: "Choose a social platform for this URL.", fields: { socialUrl: "Choose a platform." } };
    case "INVALID_SOCIAL_PLATFORM":
      return { message: "Choose Facebook, Instagram, TikTok, or YouTube.", fields: { socialUrl: "Unsupported platform." } };
    case "INVALID_SOCIAL_URL":
      return { message: "Enter a valid social media URL using http:// or https://.", fields: { socialUrl: "Invalid social URL." } };
    case "SOCIAL_PLATFORM_DOMAIN_MISMATCH":
      return { message: "The social URL domain does not match the selected platform.", fields: { socialUrl: "Choose a matching platform URL." } };
    case "FORBIDDEN_EXTERNAL_LINK_UPDATE":
      return { message: "Only the showroom owner can change website and social links.", fields: {} };
    case "LOCKED":
    case "FORBIDDEN":
    case "REJECTED":
      return { message: detail || raw, fields: {} };
    default:
      return { message: raw, fields: {} };
  }
}
// External profile link validation errors are mapped above for the showroom editor.
