import { createServerFn } from "@tanstack/react-start";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";

/** One cart row with its listing, seller and storefront context. Grouping happens in the UI. */
export const getCartFn = createServerFn({ method: "GET" })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const { data, error } = await context.supabase
      .from("cart_items")
      .select(
        "id,quantity,listing:listings(id,slug,title,amount,currency_code,price_unit,is_starting_price,status,city,seller_id,seller:sellers(id,whatsapp_e164,is_verified,storefronts(display_name,slug,city,state)))",
      )
      .eq("user_id", context.userId)
      .order("created_at");
    if (error) throw new Error(error.message);
    return (data ?? []).map((r: any) => {
      const l = r.listing;
      const s = l?.seller;
      const sf = Array.isArray(s?.storefronts) ? s.storefronts[0] : s?.storefronts;
      return {
        item_id: r.id,
        quantity: r.quantity,
        listing_id: l?.id,
        slug: l?.slug,
        title: l?.title,
        amount: l?.amount,
        currency_code: l?.currency_code,
        price_unit: l?.price_unit,
        status: l?.status,
        city: l?.city,
        seller_id: s?.id,
        seller_name: sf?.display_name ?? "Seller",
        seller_slug: sf?.slug ?? "",
        seller_verified: s?.is_verified ?? false,
        whatsapp_e164: s?.whatsapp_e164 ?? "",
      };
    });
  });

export const addToCartFn = createServerFn({ method: "POST" })
  .inputValidator((i: { listingId: string }) => i)
  .middleware([requireSupabaseAuth])
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: existing } = await sb
      .from("cart_items")
      .select("id,quantity")
      .eq("user_id", context.userId)
      .eq("listing_id", data.listingId)
      .maybeSingle();
    if (existing) {
      const { error } = await sb.from("cart_items").update({ quantity: existing.quantity + 1 }).eq("id", existing.id);
      if (error) throw new Error(error.message);
    } else {
      const { error } = await sb.from("cart_items").insert({ user_id: context.userId, listing_id: data.listingId, quantity: 1 });
      if (error) throw new Error(error.message);
    }
    return { ok: true };
  });

export const setCartQtyFn = createServerFn({ method: "POST" })
  .inputValidator((i: { itemId: string; quantity: number }) => i)
  .middleware([requireSupabaseAuth])
  .handler(async ({ context, data }) => {
    const qty = Math.floor(data.quantity);
    if (qty <= 0) {
      const { error } = await context.supabase.from("cart_items").delete().eq("id", data.itemId).eq("user_id", context.userId);
      if (error) throw new Error(error.message);
    } else {
      const { error } = await context.supabase.from("cart_items").update({ quantity: Math.min(qty, 99) }).eq("id", data.itemId).eq("user_id", context.userId);
      if (error) throw new Error(error.message);
    }
    return { ok: true };
  });

export const removeCartItemFn = createServerFn({ method: "POST" })
  .inputValidator((i: { itemId: string }) => i)
  .middleware([requireSupabaseAuth])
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
  .inputValidator((i: { listingId: string }) => i)
  .middleware([requireSupabaseAuth])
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
