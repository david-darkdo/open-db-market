import { Link } from "@tanstack/react-router";
import { BadgeCheck, Loader2, MapPin, ShoppingCart } from "lucide-react";
import { memo } from "react";
import { useCartMembership } from "@/lib/cart";
import { priceLabel, publicMediaUrl } from "@/lib/format";
import { PlanIcon } from "@/components/PlanIcon";
import { trackCardClick } from "@/lib/telemetry";

export type CardListing = {
  id?: string | null;
  listing_id?: string | null;
  seller_id?: string | null;
  slug: string;
  title: string;
  amount: number | string | null;
  currency_code: string;
  price_unit?: string | null;
  is_starting_price?: boolean | null;
  city?: string | null;
  state?: string | null;
  primary_path?: string | null;
  primary_media_path?: string | null;
  image_url?: string | null;
  seller_name?: string | null;
  seller_slug?: string | null;
  seller_avatar_path?: string | null;
  seller_verified?: boolean | null;
  seller_plan_name?: string | null;
  seller_plan_icon_key?: string | null;
  badge?: string | null;
};

/** Product card: product links and cart action are separate interactive elements. */
export const ListingCard = memo(function ListingCard({
  l,
  href,
  onSelect,
  sourceSurface,
}: {
  l: CardListing;
  href?: { to: string; params?: Record<string, string> };
  onSelect?: () => void;
  sourceSurface?: string;
}) {
  const listingId = (l.id ?? l.listing_id) || undefined;
  const { inCart, pending, addOrIncrement } = useCartMembership(listingId);
  const img = l.image_url ?? publicMediaUrl(l.primary_path ?? l.primary_media_path, "card");
  const avatar = publicMediaUrl(l.seller_avatar_path, "thumb");

  const handleSelect = () => {
    if (onSelect) {
      onSelect();
      return;
    }
    if (listingId && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(listingId)) {
      trackCardClick({
        entityType: "product",
        entityId: listingId,
        sellerId: l.seller_id ?? undefined,
        sourceComponent: sourceSurface ?? "product_card",
      });
    }
  };

  const seller = l.seller_name ? (
    <span className="flex min-w-0 items-center gap-1.5">
      <span className="grid size-5 shrink-0 place-items-center overflow-hidden rounded-full bg-secondary text-[8px] font-bold text-primary">
        {avatar ? <img src={avatar} alt="" loading="lazy" className="h-full w-full object-cover" /> : l.seller_name.slice(0, 2).toUpperCase()}
      </span>
      <span className="truncate">{l.seller_name}</span>
      {l.seller_verified && <BadgeCheck className="h-3.5 w-3.5 shrink-0 text-primary" aria-label="Verified seller" />}
    </span>
  ) : null;

  return (
    <article className="group overflow-hidden rounded-lg border bg-card shadow-card transition hover:-translate-y-0.5">
      {href ? (
        <Link to={href.to as never} params={href.params as never} onClick={handleSelect} className="block focus-visible:outline-2 focus-visible:outline-ring">
          <div className="relative aspect-square overflow-hidden bg-muted">
          {img ? (
            <img src={img} alt={l.title} loading="lazy" decoding="async" className="h-full w-full object-cover transition-transform duration-500 group-hover:scale-105" />
          ) : (
            <div className="flex h-full items-center justify-center text-xs text-muted-foreground">No image yet</div>
          )}
          {l.badge && <span className="absolute left-2 top-2 rounded-full bg-ink px-2 py-0.5 text-[10px] font-semibold uppercase tracking-wide text-ink-foreground">{l.badge}</span>}
          {l.seller_plan_icon_key && <span title={(l.seller_plan_name ?? "Seller plan") + " active"} aria-label={(l.seller_plan_name ?? "Seller plan") + " active"} className="absolute right-2 top-2 grid size-8 place-items-center rounded-full border border-white/35 bg-black/15 text-white shadow-[0_1px_8px_rgba(0,0,0,0.35)] backdrop-blur-[2px]"><PlanIcon iconKey={l.seller_plan_icon_key} className="size-[18px] drop-shadow-[0_1px_2px_rgba(0,0,0,0.55)]" /></span>}
          </div>
        </Link>
      ) : (
        <Link to="/p/$slug" params={{ slug: l.slug }} onClick={handleSelect} className="block focus-visible:outline-2 focus-visible:outline-ring">
          <div className="relative aspect-square overflow-hidden bg-muted">
            {img ? <img src={img} alt={l.title} loading="lazy" decoding="async" className="h-full w-full object-cover transition-transform duration-500 group-hover:scale-105" /> : <div className="flex h-full items-center justify-center text-xs text-muted-foreground">No image yet</div>}
            {l.badge && <span className="absolute left-2 top-2 rounded-full bg-ink px-2 py-0.5 text-[10px] font-semibold uppercase tracking-wide text-ink-foreground">{l.badge}</span>}
            {l.seller_plan_icon_key && <span title={(l.seller_plan_name ?? "Seller plan") + " active"} aria-label={(l.seller_plan_name ?? "Seller plan") + " active"} className="absolute right-2 top-2 grid size-8 place-items-center rounded-full border border-white/35 bg-black/15 text-white shadow-[0_1px_8px_rgba(0,0,0,0.35)] backdrop-blur-[2px]"><PlanIcon iconKey={l.seller_plan_icon_key} className="size-[18px] drop-shadow-[0_1px_2px_rgba(0,0,0,0.55)]" /></span>}
          </div>
        </Link>
      )}
      <div className="space-y-1 px-3 pt-3">
        {href ? (
          <Link to={href.to as never} params={href.params as never} onClick={handleSelect} className="block focus-visible:outline-2 focus-visible:outline-ring">
            <h3 className="line-clamp-2 text-sm font-semibold leading-snug text-foreground" style={{ fontFamily: "var(--font-sans)" }}>{l.title}</h3>
          </Link>
        ) : (
          <Link to="/p/$slug" params={{ slug: l.slug }} onClick={handleSelect} className="block focus-visible:outline-2 focus-visible:outline-ring">
            <h3 className="line-clamp-2 text-sm font-semibold leading-snug text-foreground" style={{ fontFamily: "var(--font-sans)" }}>{l.title}</h3>
          </Link>
        )}
        <div className="flex items-center justify-between gap-2">
          <p className="min-w-0 truncate font-display text-base font-bold text-primary">{priceLabel(l)}</p>
          {listingId && (
            <button
              type="button"
              aria-label={inCart ? `In cart: ${l.title} (add another)` : `Add ${l.title} to cart`}
              aria-pressed={inCart}
              disabled={pending}
              onClick={() => void addOrIncrement()}
              className={`grid size-7 shrink-0 place-items-center rounded-full border transition-all focus-visible:outline-2 focus-visible:outline-ring disabled:opacity-60 ${
                inCart
                  ? "border-primary bg-primary text-primary-foreground shadow-sm"
                  : "border-border bg-secondary/70 text-muted-foreground hover:border-primary/60 hover:text-primary"
              }`}
            >
              {pending ? <Loader2 className="size-3.5 animate-spin" /> : <ShoppingCart className="size-3.5" />}
            </button>
          )}
        </div>
        {(l.city || l.state) && <p className="flex items-center gap-0.5 text-[11px] text-muted-foreground"><MapPin className="h-3 w-3" />{l.city || l.state}</p>}
      </div>
      <div className="px-3 pb-3 pt-1.5 text-[11px] text-muted-foreground">
        {seller && l.seller_slug ? <Link to="/s/$slug" params={{ slug: l.seller_slug }} className="block hover:text-foreground">{seller}</Link> : seller}
      </div>
    </article>
  );
});
