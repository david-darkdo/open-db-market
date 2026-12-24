import { Link } from "@tanstack/react-router";
import { BadgeCheck, Briefcase, MapPin } from "lucide-react";
import { memo, useEffect, useRef } from "react";
import { PlanIcon } from "@/components/PlanIcon";
import { priceLabel, publicMediaUrl, whatsappLink } from "@/lib/format";
import { SITE_ORIGIN } from "@/lib/seo";
import { WhatsAppIcon } from "@/components/WhatsAppIcon";
import { trackCardClick, trackWhatsAppInquiry } from "@/lib/telemetry";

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
  seller_plan_name?: string | null;
  seller_plan_icon_key?: string | null;
};

/**
 * Service card: strictly matches ListingCard's visual architecture, dimensions,
 * spacing, typography, and content hierarchy.
 *
 * Distinctive action: compact circular green WhatsApp button (replaces Add to Cart).
 * Body click navigates to /service/$slug.
 * Provider row navigates to /s/$slug.
 */
export const ServiceCard = memo(function ServiceCard({
  s,
  onSelect,
  onWhatsAppClick,
  sourceSurface,
}: {
  s: CardService;
  onSelect?: () => void;
  onWhatsAppClick?: (e: React.MouseEvent) => void;
  sourceSurface?: string;
}) {
  const mediaKind = String(s.primary_media_kind ?? "").toLowerCase();
  const mediaPath = String(s.primary_media_path ?? "");
  // Be tolerant of MIME-style kinds and legacy media paths. A video asset
  // must not be sent through the image URL transformer or rendered as <img>.
  const isVideo =
    mediaKind === "video" ||
    mediaKind.startsWith("video/") ||
    /\\.(mp4|m4v|mov|webm|ogv)(?:$|[?#])/i.test(mediaPath);
  const mediaUrl = publicMediaUrl(s.primary_media_path, isVideo ? undefined : "card");
  const avatar = publicMediaUrl(s.seller_avatar_path, "thumb");
  const videoRef = useRef<HTMLVideoElement | null>(null);

  // Auto-play/pause video cleanly when card enters/leaves viewport
  useEffect(() => {
    if (!isVideo || !videoRef.current) return;
    const video = videoRef.current;
    video.defaultMuted = true;
    video.muted = true;
    video.play().catch(() => {
      // Autoplay policies safely handled
    });
    if (typeof IntersectionObserver === "undefined") return;

    const observer = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            video.play().catch(() => {
              // Autoplay policies safely handled
            });
          } else {
            video.pause();
          }
        });
      },
      { threshold: 0.25 }
    );

    observer.observe(video);
    return () => observer.disconnect();
  }, [isVideo, mediaUrl]);

  const waUrl = s.seller_whatsapp
    ? whatsappLink(
        s.seller_whatsapp,
        s.seller_name ?? s.title,
        [
          {
            title: s.title,
            quantity: 1,
            url: `${SITE_ORIGIN}/service/${s.slug}`,
            price: priceLabel(s),
          },
        ]
      )
    : null;

  const handleSelect = () => {
    if (onSelect) {
      onSelect();
      return;
    }
    if (s.id && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s.id)) {
      trackCardClick({
        entityType: "service",
        entityId: s.id,
        sellerId: s.seller_id,
        sourceComponent: sourceSurface ?? "service_card",
      });
    }
  };

  const seller = s.seller_name ? (
    <span className="flex min-w-0 items-center gap-1.5">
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
  ) : null;

  return (
    <article className="group overflow-hidden rounded-lg border bg-card shadow-card transition hover:-translate-y-0.5">
      <Link
        to="/service/$slug"
        params={{ slug: s.slug }}
        onClick={handleSelect}
        className="block focus-visible:outline-2 focus-visible:outline-ring"
      >
        <div className="relative aspect-square overflow-hidden bg-muted">
          {mediaUrl ? (
            isVideo ? (
              <video
                ref={videoRef}
                src={mediaUrl}
                autoPlay
                muted
                loop
                playsInline
                preload="metadata"
                className="h-full w-full object-cover"
              />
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
              <Briefcase className="size-5 opacity-40" />
              <span>No preview yet</span>
            </div>
          )}
          {s.seller_plan_icon_key && (
            <span
              title={(s.seller_plan_name ?? "Promoted service") + " active"}
              aria-label={(s.seller_plan_name ?? "Promoted service") + " active"}
              className="absolute right-2 top-2 grid size-8 place-items-center rounded-full border border-white/35 bg-black/15 text-white shadow-[0_1px_8px_rgba(0,0,0,0.35)] backdrop-blur-[2px]"
            >
              <PlanIcon iconKey={s.seller_plan_icon_key} className="size-[18px] drop-shadow-[0_1px_2px_rgba(0,0,0,0.55)]" />
            </span>
          )}
        </div>

        <div className="px-3 pt-3">
          <h3
            className="line-clamp-2 text-sm font-semibold leading-snug text-foreground"
            style={{ fontFamily: "var(--font-sans)" }}
          >
            {s.title}
          </h3>
        </div>
      </Link>

      <div className="space-y-1 px-3 pt-1">
        <div className="flex items-center justify-between gap-2">
          <Link
            to="/service/$slug"
            params={{ slug: s.slug }}
            onClick={handleSelect}
            className="min-w-0 truncate font-display text-base font-bold text-primary focus-visible:outline-2 focus-visible:outline-ring"
          >
            {priceLabel(s)}
          </Link>
          {waUrl && (
            <a
              href={waUrl}
              target="_blank"
              rel="noopener noreferrer"
              aria-label={`Contact ${s.seller_name || "provider"} on WhatsApp about ${s.title}`}
              title="Contact on WhatsApp"
              onClick={(e) => {
                e.stopPropagation();
                onWhatsAppClick?.(e);
                if (s.id && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s.id)) {
                  trackWhatsAppInquiry({
                    entityType: "service",
                    entityId: s.id,
                    sellerId: s.seller_id,
                    sourceComponent: "service_card",
                  });
                }
              }}
              className="grid size-7 shrink-0 place-items-center rounded-full bg-[#25D366] text-white shadow-xs transition-all hover:bg-[#20ba59] focus-visible:outline-2 focus-visible:outline-ring"
            >
              <WhatsAppIcon className="size-4 fill-white" />
            </a>
          )}
        </div>
        {(s.city || s.state) && (
          <Link
            to="/service/$slug"
            params={{ slug: s.slug }}
            onClick={handleSelect}
            className="flex items-center gap-0.5 text-[11px] text-muted-foreground"
          >
            <MapPin className="h-3 w-3 shrink-0" />
            <span className="truncate">{[s.city, s.state].filter(Boolean).join(", ")}</span>
          </Link>
        )}
      </div>

      <div className="px-3 pb-3 pt-1.5 text-[11px] text-muted-foreground">
        {seller && s.seller_slug ? (
          <Link to="/s/$slug" params={{ slug: s.seller_slug }} className="block hover:text-foreground">
            {seller}
          </Link>
        ) : (
          seller
        )}
      </div>
    </article>
  );
});
