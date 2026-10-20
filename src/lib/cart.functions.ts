import { createServerFn } from "@tanstack/react-start";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";

export type CartItemRow = {
  item_id: string;
  quantity: number;
  listing_id: string;
  slug: string;
  title: string;
  amount: number | string | null;
  currency_code: string;
  price_unit: string | null;
  is_starting_price: boolean | null;
  status: string;
  city: string | null;
  state: string | null;
  primary_path: string | null;
  seller_id: string;
  seller_name: string;
  seller_slug: string;
  seller_verified: boolean;
  whatsapp_e164: string;
};

export function mapCartItemRow(r: any): CartItemRow {
  const l = r.listing;
  const s = l?.seller;
  const sf = Array.isArray(s?.storefronts) ? s.storefronts[0] : s?.storefronts;
  const primaryMedia = (l?.listing_media ?? []).find((m: any) => m.role === "primary") ?? l?.listing_media?.[0];
  return {
    item_id: r.id,
    quantity: Number(r.quantity ?? 1),
    listing_id: l?.id ?? r.listing_id,
    slug: l?.slug ?? "",
    title: l?.title ?? "Product",
    amount: l?.amount ?? null,
    currency_code: l?.currency_code ?? "NGN",
    price_unit: l?.price_unit ?? null,
    is_starting_price: l?.is_starting_price ?? false,
    status: l?.status ?? "draft",
    city: l?.city ?? sf?.city ?? null,
    state: l?.state ?? sf?.state ?? null,
    primary_path: primaryMedia?.media?.storage_path ?? null,
    seller_id: s?.id ?? l?.seller_id ?? "unknown",
    seller_name: sf?.display_name ?? "Seller",
    seller_slug: sf?.slug ?? "",
    seller_verified: s?.is_verified ?? false,
    whatsapp_e164: s?.whatsapp_e164 ?? "",
  };
}

export const CART_SELECT =
  "id,quantity,listing_id,listing:listings(id,slug,title,amount,currency_code,price_unit,is_starting_price,status,city,state,seller_id,listing_media(role,media:media_assets(storage_path)),seller:sellers(id,whatsapp_e164,is_verified,storefronts(display_name,slug,city,state)))";

/** One cart row with its listing, primary media, seller and storefront context. Grouping happens in the UI. */
export const getCartFn = createServerFn({ method: "GET" })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const { data, error } = await context.supabase
      .from("cart_items")
      .select(CART_SELECT)
      .eq("user_id", context.userId)
      .order("created_at");
    if (error) throw new Error(error.message);
    return (data ?? []).map(mapCartItemRow);
  });

export const addToCartFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { listingId: string }) => i)
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: existing } = await sb
      .from("cart_items")
      .select("id,quantity")
      .eq("user_id", context.userId)
      .eq("listing_id", data.listingId)
      .maybeSingle();
    if (existing) {
      const nextQty = Math.min(99, Number(existing.quantity) + 1);
      const { error } = await sb.from("cart_items").update({ quantity: nextQty }).eq("id", existing.id);
      if (error) throw new Error(error.message);
      return { ok: true, id: existing.id as string, quantity: nextQty };
    } else {
      const { data: inserted, error } = await sb
        .from("cart_items")
        .insert({ user_id: context.userId, listing_id: data.listingId, quantity: 1 })
        .select("id,quantity")
        .single();
      if (error) throw new Error(error.message);
      return { ok: true, id: inserted.id as string, quantity: Number(inserted.quantity) };
    }
  });

export const setCartQtyFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { itemId: string; quantity: number }) => i)
  .handler(async ({ context, data }) => {
    const qty = Math.floor(data.quantity);
    if (qty <= 0) {
      const { error } = await context.supabase.from("cart_items").delete().eq("id", data.itemId).eq("user_id", context.userId);
      if (error) throw new Error(error.message);
      return { ok: true, quantity: 0 };
    } else {
      const nextQty = Math.min(qty, 99);
      const { error } = await context.supabase.from("cart_items").update({ quantity: nextQty }).eq("id", data.itemId).eq("user_id", context.userId);
      if (error) throw new Error(error.message);
      return { ok: true, quantity: nextQty };
    }
  });

export const removeCartItemFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { itemId: string }) => i)
  .handler(async ({ context, data }) => {
    const { error } = await context.supabase.from("cart_items").delete().eq("id", data.itemId).eq("user_id", context.userId);
    if (error) throw new Error(error.message);
    return { ok: true };
  });

export const clearCartFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const { error } = await context.supabase.from("cart_items").delete().eq("user_id", context.userId);
    if (error) throw new Error(error.message);
    return { ok: true };
  });

export const toggleSavedFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { listingId: string }) => i)
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: existing } = await sb
      .from("saved_items")
      .select("id")
      .eq("user_id", context.userId)
      .eq("listing_id", data.listingId)
      .maybeSingle();
    if (existing) {
      const { error } = await sb.from("saved_items").delete().eq("id", existing.id);
      if (error) throw new Error(error.message);
      return { saved: false };
    }
    const { error } = await sb.from("saved_items").insert({ user_id: context.userId, listing_id: data.listingId });
    if (error) throw new Error(error.message);
    return { saved: true };
  });

export const getSavedFn = createServerFn({ method: "GET" })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const { data, error } = await context.supabase
      .from("saved_items")
      .select("id,listing:listings(id,slug,title,amount,currency_code,price_unit,is_starting_price,city,status,listing_media(role,media:media_assets(storage_path)))")
      .eq("user_id", context.userId)
      .order("created_at", { ascending: false });
    if (error) throw new Error(error.message);
    return (data ?? []).flatMap((r: any) => {
      const l = r.listing;
      if (!l) return [];
      return [{
        saved_id: r.id,
        id: l.id,
        slug: l.slug,
        title: l.title,
        amount: l.amount,
        currency_code: l.currency_code,
        price_unit: l.price_unit,
        is_starting_price: l.is_starting_price,
        city: l.city,
        status: l.status,
        primary_path: l.listing_media?.find((x: any) => x.role === "primary")?.media?.storage_path ?? null,
      }];
    });
  });
