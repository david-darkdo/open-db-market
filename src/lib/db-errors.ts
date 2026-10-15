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
      return { message: `Plan limit reached — ${detail}. Unpublish a listing or upgrade.`, fields: {} };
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
    case "LOCKED":
    case "FORBIDDEN":
    case "REJECTED":
      return { message: detail || raw, fields: {} };
    default:
      return { message: raw, fields: {} };
  }
}
