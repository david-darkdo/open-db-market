import { Link } from "@tanstack/react-router";
import { BadgeCheck, Briefcase, MapPin, Wrench } from "lucide-react";
import { memo } from "react";
import { publicMediaUrl } from "@/lib/format";
import type { ProviderV2Item } from "@/lib/search.functions";

export const ProviderCard = memo(function ProviderCard({
  provider,
  onSelect,
}: {
  provider: ProviderV2Item;
  onSelect?: () => void;
}) {
  const avatar = publicMediaUrl(provider.avatar_path, "thumb");
  const isApproximate = provider.location_precision === "approximate_city";

  return (
    <div className="group relative flex flex-col justify-between overflow-hidden rounded-2xl border bg-card p-4 shadow-sm transition hover:shadow-md hover:border-primary/40">
      <div>
        <div className="flex items-start gap-3">
          <div className="relative size-12 shrink-0 overflow-hidden rounded-full border bg-muted">
            {avatar ? (
              <img
                src={avatar}
                alt={provider.display_name}
                className="h-full w-full object-cover"
                loading="lazy"
              />
            ) : (
              <div className="grid h-full place-items-center text-xs font-bold text-muted-foreground">
                {provider.display_name.slice(0, 2).toUpperCase()}
              </div>
            )}
          </div>
          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-1.5">
              <Link
                to="/s/$slug"
                params={{ slug: provider.slug }}
                onClick={() => onSelect?.()}
                className="truncate font-semibold text-sm text-foreground hover:text-primary transition"
              >
                {provider.display_name}
              </Link>
              {provider.is_verified && (
                <BadgeCheck className="size-4 shrink-0 fill-primary text-primary-foreground" />
              )}
            </div>
            {provider.tagline && (
              <p className="line-clamp-1 text-xs text-muted-foreground mt-0.5">
                {provider.tagline}
              </p>
            )}
            <div className="mt-1 flex items-center gap-1.5 text-xs text-muted-foreground">
              <MapPin className="size-3 shrink-0 text-muted-foreground/70" />
              <span className="truncate">
                {provider.city ? `${provider.city}, ` : ""}{provider.state || "Nigeria"}
              </span>
              {isApproximate && (
                <span className="rounded bg-amber-50 px-1 py-0.2 text-[9px] font-medium text-amber-700 border border-amber-200/60">
                  Approx. Area
                </span>
              )}
            </div>
          </div>
        </div>

        {provider.bio && (
          <p className="mt-3 line-clamp-2 text-xs leading-relaxed text-muted-foreground/90">
            {provider.bio}
          </p>
        )}

        {provider.sample_service_titles && provider.sample_service_titles.length > 0 && (
          <div className="mt-3 flex flex-wrap gap-1.5">
            {provider.sample_service_titles.map((title, i) => (
              <span
                key={i}
                className="inline-flex items-center gap-1 rounded-full bg-secondary/80 px-2 py-0.5 text-[10px] font-medium text-secondary-foreground"
              >
                <Wrench className="size-2.5 opacity-60" />
                <span className="truncate max-w-[140px]">{title}</span>
              </span>
            ))}
          </div>
        )}
      </div>

      <div className="mt-4 flex items-center justify-between border-t pt-3">
        <span className="inline-flex items-center gap-1 text-[11px] font-semibold text-primary">
          <Briefcase className="size-3" />
          <span>{provider.active_services_count} active service{provider.active_services_count === 1 ? "" : "s"}</span>
        </span>
        <Link
          to="/s/$slug"
          params={{ slug: provider.slug }}
          onClick={() => onSelect?.()}
          className="rounded-full border border-primary/30 bg-primary/5 px-3 py-1 text-xs font-semibold text-primary transition hover:bg-primary hover:text-primary-foreground"
        >
          View Profile
        </Link>
      </div>
    </div>
  );
});
