import { Link } from "@tanstack/react-router";
import { BadgeCheck, MapPin } from "lucide-react";
import { priceLabel, publicMediaUrl } from "@/lib/format";

export type CardListing = {
  slug: string;
  title: string;
  amount: number | string | null;
  currency_code: string;
  price_unit?: string | null;
  is_starting_price?: boolean | null;
  city?: string | null;
  state?: string | null;
  primary_path?: string | null;
  image_url?: string | null;
  seller_name?: string | null;
  seller_verified?: boolean | null;
  badge?: string | null;
};

export function ListingCard({ l, href }: { l: CardListing; href?: { to: string; params?: Record<string, string> } }) {
  const img = l.image_url ?? publicMediaUrl(l.primary_path);
  const inner = (
    <>
      <div className="relative aspect-square overflow-hidden bg-muted">
        {img ? (
          <img src={img} alt={l.title} loading="lazy" className="h-full w-full object-cover transition-transform duration-500 group-hover:scale-105" />
        ) : (
          <div className="flex h-full items-center justify-center text-xs text-muted-foreground">No image yet</div>
        )}
        {l.badge && (
          <span className="absolute left-2 top-2 rounded-full bg-ink px-2 py-0.5 text-[10px] font-semibold uppercase tracking-wide text-ink-foreground">
            {l.badge}
          </span>
        )}
      </div>
      <div className="space-y-1 p-3">
        <h3 className="line-clamp-2 text-sm font-semibold leading-snug text-foreground" style={{ fontFamily: "var(--font-sans)" }}>{l.title}</h3>
        <p className="font-display text-base font-bold text-foreground">{priceLabel(l)}</p>
        <div className="flex items-center justify-between gap-2 text-[11px] text-muted-foreground">
          {l.seller_name && (
            <span className="flex min-w-0 items-center gap-1 truncate">
              <span className="truncate">{l.seller_name}</span>
              {l.seller_verified && <BadgeCheck className="h-3 w-3 shrink-0 text-primary" />}
            </span>
          )}
          {(l.city || l.state) && (
            <span className="flex shrink-0 items-center gap-0.5">
              <MapPin className="h-3 w-3" />
              {l.city || l.state}
            </span>
          )}
        </div>
      </div>
    </>
  );
  const cls = "group block overflow-hidden rounded-lg border bg-card shadow-card transition hover:-translate-y-0.5 focus-visible:outline-2 focus-visible:outline-ring";
  if (href) return <Link to={href.to as never} params={href.params as never} className={cls}>{inner}</Link>;
  return <Link to="/p/$slug" params={{ slug: l.slug }} className={cls}>{inner}</Link>;
}
