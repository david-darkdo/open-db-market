import { Link } from "@tanstack/react-router";
import { BadgeCheck, MapPin, Store, Tag } from "lucide-react";
import { memo } from "react";
import { publicMediaUrl } from "@/lib/format";
import type { ShowroomV2Item } from "@/lib/search.functions";

export const ShowroomCard = memo(function ShowroomCard({
  showroom,
  onSelect,
}: {
  showroom: ShowroomV2Item;
  onSelect?: () => void;
}) {
  const avatar = publicMediaUrl(showroom.avatar_path, "thumb");
  const cover = publicMediaUrl(showroom.cover_path, "card");
  const isApproximate = showroom.location_precision === "approximate_city";

  return (
    <div className="group relative flex flex-col justify-between overflow-hidden rounded-2xl border bg-card shadow-sm transition hover:shadow-md hover:border-primary/40">
      <div>
        {/* Cover Banner */}
        <div className="relative h-24 w-full overflow-hidden bg-muted">
          {cover ? (
            <img
              src={cover}
              alt=""
              className="h-full w-full object-cover transition duration-300 group-hover:scale-105"
              loading="lazy"
            />
          ) : (
            <div className="h-full w-full bg-gradient-to-r from-primary/10 via-primary/5 to-muted" />
          )}
          <span className="absolute right-2 top-2 rounded-full bg-background/90 px-2 py-0.5 text-[10px] font-semibold backdrop-blur text-foreground">
            {showroom.active_listings_count} Products
          </span>
        </div>

        {/* Showroom Identity */}
        <div className="px-4 pb-3 pt-2">
          <div className="flex items-end gap-3 -mt-8 mb-2">
            <div className="relative size-12 shrink-0 overflow-hidden rounded-full border-2 border-background bg-card shadow">
              {avatar ? (
                <img
                  src={avatar}
                  alt={showroom.display_name}
                  className="h-full w-full object-cover"
                  loading="lazy"
                />
              ) : (
                <div className="grid h-full place-items-center text-xs font-bold text-muted-foreground">
                  {showroom.display_name.slice(0, 2).toUpperCase()}
                </div>
              )}
            </div>
            <div className="min-w-0 flex-1 pb-1">
              <div className="flex items-center gap-1.5">
                <Link
                  to="/s/$slug"
                  params={{ slug: showroom.slug }}
                  onClick={() => onSelect?.()}
                  className="truncate font-semibold text-sm text-foreground hover:text-primary transition"
                >
                  {showroom.display_name}
                </Link>
                {showroom.is_verified && (
                  <BadgeCheck className="size-4 shrink-0 fill-primary text-primary-foreground" />
                )}
              </div>
            </div>
          </div>

          {showroom.tagline && (
            <p className="line-clamp-1 text-xs text-muted-foreground">
              {showroom.tagline}
            </p>
          )}

          <div className="mt-2 flex items-center gap-1.5 text-xs text-muted-foreground">
            <MapPin className="size-3 shrink-0 text-muted-foreground/70" />
            <span className="truncate">
              {showroom.city ? `${showroom.city}, ` : ""}{showroom.state || "Nigeria"}
            </span>
            {isApproximate && (
              <span className="rounded bg-amber-50 px-1 py-0.2 text-[9px] font-medium text-amber-700 border border-amber-200/60">
                Approx. Area
              </span>
            )}
          </div>

          {showroom.sample_categories && showroom.sample_categories.length > 0 && (
            <div className="mt-3 flex flex-wrap gap-1">
              {showroom.sample_categories.map((cat, i) => (
                <span
                  key={i}
                  className="inline-flex items-center gap-1 rounded bg-muted px-1.5 py-0.5 text-[10px] text-muted-foreground"
                >
                  <Tag className="size-2.5 opacity-60" />
                  <span>{cat}</span>
                </span>
              ))}
            </div>
          )}
        </div>
      </div>

      <div className="border-t px-4 py-3 bg-muted/20 flex items-center justify-between">
        <span className="inline-flex items-center gap-1 text-[11px] font-medium text-muted-foreground">
          <Store className="size-3 text-primary" />
          <span>Showroom</span>
        </span>
        <Link
          to="/s/$slug"
          params={{ slug: showroom.slug }}
          onClick={() => onSelect?.()}
          className="rounded-full border border-primary/30 bg-primary/5 px-3 py-1 text-xs font-semibold text-primary transition hover:bg-primary hover:text-primary-foreground"
        >
          Visit Showroom
        </Link>
      </div>
    </div>
  );
});
