import fs from 'node:fs';

let content = fs.readFileSync('src/lib/public.functions.ts', 'utf-8');

// 1. Update searchSellersFn
const oldSearchSellers = `export const searchSellersFn = createServerFn({ method: 'GET' }).inputValidator((i:{q:string})=>i).handler(async ({data})=>{
 const sb=await db();const r=await sb.rpc('search_directory',{p_query:data.q,p_kind:'seller'});if(r.error)throw new Error(r.error.message);return (r.data ?? []).map(r=>({display_name:r.title,slug:r.slug,tagline:r.description,city:r.city,state:r.state}));
});`;

const newSearchSellers = `export const searchSellersFn = createServerFn({ method: 'GET' })
  .inputValidator((i: { q: string }) => i)
  .handler(async ({ data }) => {
    const q = (data?.q ?? '').trim();
    if (q.length < 2) return [];
    const sb = await db();
    const r = await sb.rpc('search_directory', { p_query: q, p_kind: 'seller' });
    if (r.error) throw new Error(r.error.message);
    return (r.data ?? []).map((row: any) => ({
      display_name: row.title,
      slug: row.slug,
      tagline: row.description,
      city: row.city,
      state: row.state,
    }));
  });`;

if (content.includes("export const searchSellersFn")) {
  const sellerFnIdx = content.indexOf("export const searchSellersFn");
  const nextFnIdx = content.indexOf("export const getRequestOrigin", sellerFnIdx);
  content = content.slice(0, sellerFnIdx) + newSearchSellers + "\n\n" + content.slice(nextFnIdx);
  console.log("Updated searchSellersFn");
}

// 2. Replace getServicesMarketplaceFn and add getServiceFn
const serviceMarketplaceIdx = content.indexOf("export const getServicesMarketplaceFn");
const newServiceFns = `export const getServicesMarketplaceFn = createServerFn({ method: "GET" })
  .inputValidator(
    (i?: {
      q?: string;
      category?: string;
      subcategory?: string;
      city?: string;
      state?: string;
      limit?: number;
      offset?: number;
    }) => i ?? {}
  )
  .handler(async ({ data }) => {
    try {
      const sb = await db();

      // Resolve category ID if category slug provided
      let categoryId: string | null = null;
      if (data?.category) {
        const { data: cat } = await sb.from("categories").select("id").eq("slug", data.category).maybeSingle();
        if (cat) categoryId = cat.id;
        else return { items: [], total: 0 };
      }

      // Resolve subcategory ID if subcategory slug provided
      let subcategoryId: string | null = null;
      if (data?.subcategory) {
        const { data: sub } = await sb.from("subcategories").select("id").eq("slug", data.subcategory).maybeSingle();
        if (sub) subcategoryId = sub.id;
        else return { items: [], total: 0 };
      }

      let query = sb
        .from("services")
        .select(\`
          id,
          title,
          slug,
          description,
          amount,
          currency_code,
          price_unit,
          is_starting_price,
          city,
          state,
          seller_id,
          created_at,
          category:categories(id,name,slug),
          subcategory:subcategories(id,name,slug),
          seller:sellers!inner(id,is_verified,whatsapp_e164,status),
          service_media(id,position,media:media_assets(storage_path,kind)),
          service_attribute_values(id,value_text,value_number,value_bool,attr:attribute_definitions(key,label,unit,data_type))
        \`, { count: "exact" })
        .eq("status", "published")
        .eq("seller.status", "active");

      if (categoryId) {
        query = query.eq("category_id", categoryId);
      }
      if (subcategoryId) {
        query = query.eq("subcategory_id", subcategoryId);
      }
      if (data?.city) {
        query = query.ilike("city", \`%\${data.city}%\`);
      }
      if (data?.state) {
        query = query.ilike("state", \`%\${data.state}%\`);
      }
      if (data?.q) {
        query = query.or(\`title.ilike.%\${data.q}%,description.ilike.%\${data.q}%\`);
      }

      const offset = data?.offset ?? 0;
      const limit = data?.limit ?? 30;

      const { data: rows, error, count } = await query
        .order("created_at", { ascending: false })
        .range(offset, offset + limit - 1);

      if (error) {
        console.error("getServicesMarketplaceFn query error:", error);
        return { items: [], total: 0 };
      }

      const sellerIds = [...new Set((rows ?? []).map((s: any) => s.seller_id).filter(Boolean))];
      const stores = sellerIds.length
        ? (
            await sb
              .from("storefronts")
              .select("seller_id,display_name,slug,city,state,avatar:media_assets!storefronts_avatar_media_id_fkey(storage_path)")
              .in("seller_id", sellerIds)
          ).data ?? []
        : [];

      const storeBySeller = new Map(stores.map((st: any) => [st.seller_id, st]));

      const items = (rows ?? []).map((s: any) => ({
        ...s,
        store: storeBySeller.get(s.seller_id) ?? null,
      }));

      return {
        items,
        total: count ?? items.length,
      };
    } catch (err) {
      console.error("getServicesMarketplaceFn error:", err);
      return { items: [], total: 0 };
    }
  });

export const getServiceFn = createServerFn({ method: "GET" })
  .inputValidator((i: { slug: string }) => i)
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const { data: s, error } = await sb
        .from("services")
        .select(\`
          id,
          title,
          slug,
          description,
          amount,
          currency_code,
          price_unit,
          is_starting_price,
          city,
          state,
          country_code,
          published_at,
          created_at,
          updated_at,
          seller_id,
          category:categories(id,name,slug),
          subcategory:subcategories(id,name,slug),
          seller:sellers(id,is_verified,whatsapp_e164,status,mode),
          service_media(id,position,caption,media:media_assets(storage_path,kind)),
          service_attribute_values(id,value_text,value_number,value_bool,attr:attribute_definitions(key,label,unit,data_type,sort_order))
        \`)
        .eq("slug", data.slug)
        .eq("status", "published")
        .maybeSingle();

      if (error) {
        console.error("getServiceFn query error:", error);
        return null;
      }
      if (!s) return null;
      if (s.seller && s.seller.status !== "active") return null;

      // Entitlement check
      const { data: quota, error: quotaErr } = await sb.rpc("seller_entitlement", {
        _seller: s.seller_id,
        _key: "max_active_services",
      });
      if (quotaErr) {
        console.error("service entitlement error:", quotaErr);
      }
      if (Number(quota ?? 0) <= 0) return null;

      const { data: store } = await sb
        .from("storefronts")
        .select("display_name,slug,city,state,bio,tagline,logo_path,avatar:media_assets!storefronts_avatar_media_id_fkey(storage_path)")
        .eq("seller_id", s.seller_id)
        .maybeSingle();

      return {
        service: s,
        store: store ?? null,
        media: (s.service_media ?? [])
          .sort((a: any, b: any) => (a.position ?? 0) - (b.position ?? 0))
          .map((m: any) => ({
            id: m.id,
            caption: m.caption,
            storage_path: m.media?.storage_path ?? null,
            kind: m.media?.kind ?? "image",
          })),
        attributes: (s.service_attribute_values ?? [])
          .map((v: any) => {
            const val =
              v.value_text ??
              (v.value_number !== null
                ? \`\${v.value_number}\${v.attr?.unit ? " " + v.attr.unit : ""}\`
                : v.value_bool
                ? "Yes"
                : "No");
            return {
              label: v.attr?.label ?? "",
              value: val,
              order: v.attr?.sort_order ?? 0,
            };
          })
          .sort((a: any, b: any) => a.order - b.order),
      };
    } catch (err) {
      console.error("getServiceFn error:", err);
      return null;
    }
  });
`;

if (serviceMarketplaceIdx !== -1) {
  content = content.slice(0, serviceMarketplaceIdx) + newServiceFns;
  fs.writeFileSync('src/lib/public.functions.ts', content, 'utf-8');
  console.log('Successfully updated public.functions.ts with getServicesMarketplaceFn and getServiceFn');
} else {
  console.error('Could not find getServicesMarketplaceFn in public.functions.ts');
}
