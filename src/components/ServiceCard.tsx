import { Link } from "@tanstack/react-router";
import { BadgeCheck, Briefcase, MapPin, MessageCircle, Video } from "lucide-react";
import { memo } from "react";
import { Button } from "@/components/ui/button";
import { priceLabel, publicMediaUrl, whatsappLink } from "@/lib/format";

export type CardService = {
  id: string;
  slug: string;
  title: string;
  description?: string | null;
  amount: number | string | null;
  currency_code: string;
  price_unit?: string | null;
  is_starting_price?: boolean | null;
  city?: string | null;
  state?: string | null;
  primary_media_path?: string | null;
  primary_media_kind?: "image" | "video" | string | null;
  category_name?: string | null;
  seller_id?: string;
  seller_name?: string | null;
  seller_slug?: string | null;
  seller_avatar_path?: string | null;
  seller_verified?: boolean | null;
  seller_whatsapp?: string | null;
};

/**
 * Service card: shared visual layout primitive matching ListingCard.
 * Body click navigates to `/service/$slug`.
 * Provider identity links to `/s/$slug`.
 * Single primary action is green WhatsApp enquiry.
 */
export const ServiceCard = memo(function ServiceCard({ s }: { s: CardService }) {
  const isVideo = s.primary_media_kind === "video";
  const mediaUrl = publicMediaUrl(s.primary_media_path, isVideo ? undefined : "card");
  const avatar = publicMediaUrl(s.seller_avatar_path, "thumb");

  const waUrl = s.seller_whatsapp
    ? whatsappLink(
        s.seller_whatsapp,
        s.seller_name ?? s.title,
        [
          {
            title: s.title,
            quantity: 1,
            url: typeof window === "undefined" ? `/service/${s.slug}` : `${window.location.origin}/service/${s.slug}`,
            price: priceLabel(s),
          },
        ]
      )
    : null;

  return (
    <article className="group flex flex-col justify-between overflow-hidden rounded-lg border bg-card shadow-card transition hover:-translate-y-0.5">
      <Link
        to="/service/$slug"
        params={{ slug: s.slug }}
        className="block focus-visible:outline-2 focus-visible:outline-ring"
      >
        <div className="relative aspect-square overflow-hidden bg-muted">
          {mediaUrl ? (
            isVideo ? (
              <div className="relative size-full bg-black">
                <video
                  src={mediaUrl}
                  preload="metadata"
                  muted
                  playsInline
                  className="size-full object-cover"
                />
                <div className="absolute inset-0 bg-black/20" />
                <span className="absolute bottom-2 left-2 flex items-center gap-1 rounded bg-black/75 px-1.5 py-0.5 text-[10px] font-semibold text-white backdrop-blur-xs">
                  <Video className="size-3 text-white" />
                  <span>Video</span>
                </span>
              </div>
            ) : (
              <img
                src={mediaUrl}
                alt={s.title}
                loading="lazy"
                decoding="async"
                className="h-full w-full object-cover transition-transform duration-500 group-hover:scale-105"
              />
            )
          ) : (
            <div className="flex h-full flex-col items-center justify-center gap-1 text-xs text-muted-foreground">
              <Briefcase className="size-6 opacity-40" />
              <span>No preview</span>
            </div>
          )}

          {s.category_name && (
            <span className="absolute left-2 top-2 rounded-full bg-background/90 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wider text-primary shadow-xs backdrop-blur-xs">
              {s.category_name}
            </span>
          )}
        </div>

        <div className="space-y-1 px-3 pt-3">
          <h3
            className="line-clamp-2 text-sm font-semibold leading-snug text-foreground"
            style={{ fontFamily: "var(--font-sans)" }}
          >
            {s.title}
          </h3>
          <p className="min-w-0 truncate font-display text-base font-bold text-primary">
            {priceLabel(s)}
          </p>
          {(s.city || s.state) && (
            <p className="flex items-center gap-0.5 text-[11px] text-muted-foreground">
              <MapPin className="h-3 w-3 shrink-0" />
              <span className="truncate">{[s.city, s.state].filter(Boolean).join(", ")}</span>
            </p>
          )}
        </div>
      </Link>

      <div className="px-3 pb-3 pt-2 space-y-2.5">
        {s.seller_name && s.seller_slug ? (
          <Link
            to="/s/$slug"
            params={{ slug: s.seller_slug }}
            onClick={(e) => e.stopPropagation()}
            className="flex min-w-0 items-center gap-1.5 text-[11px] text-muted-foreground hover:text-foreground transition"
          >
            <span className="grid size-5 shrink-0 place-items-center overflow-hidden rounded-full bg-secondary text-[8px] font-bold text-primary">
              {avatar ? (
                <img src={avatar} alt="" loading="lazy" className="h-full w-full object-cover" />
              ) : (
                s.seller_name.slice(0, 2).toUpperCase()
              )}
            </span>
            <span className="truncate">{s.seller_name}</span>
            {s.seller_verified && (
              <BadgeCheck className="h-3.5 w-3.5 shrink-0 text-primary" aria-label="Verified provider" />
            )}
          </Link>
        ) : s.seller_name ? (
          <span className="flex min-w-0 items-center gap-1.5 text-[11px] text-muted-foreground">
            <span className="grid size-5 shrink-0 place-items-center overflow-hidden rounded-full bg-secondary text-[8px] font-bold text-primary">
              {avatar ? (
                <img src={avatar} alt="" loading="lazy" className="h-full w-full object-cover" />
              ) : (
                s.seller_name.slice(0, 2).toUpperCase()
              )}
            </span>
            <span className="truncate">{s.seller_name}</span>
            {s.seller_verified && (
              <BadgeCheck className="h-3.5 w-3.5 shrink-0 text-primary" aria-label="Verified provider" />
            )}
          </span>
        ) : null}

        {waUrl && (
          <Button
            asChild
            size="sm"
            variant="whatsapp"
            className="w-full text-xs font-semibold h-8"
            onClick={(e) => e.stopPropagation()}
          >
            <a href={waUrl} target="_blank" rel="noopener noreferrer">
              <MessageCircle className="mr-1.5 size-3.5" /> Enquire on WhatsApp
            </a>
          </Button>
        )}
      </div>
    </article>
  );
});
