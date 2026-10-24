import { Link } from "@tanstack/react-router";
import { Grid2X2, LayoutGrid } from "lucide-react";
import type { ReactNode } from "react";
import { publicMediaUrl } from "@/lib/format";

export type CategoryBubble = { name: string; slug: string; image_path?: string | null; icon?: ReactNode };
export type LinkSpec = { to: string; search?: Record<string, string> };

/**
 * Category Carousel:
 * - Stationary "All" circular button on the left (z-10, no bleed-through).
 * - Seamlessly moving category bubbles.
 * - RTL for product categories, LTR for service categories.
 * - Automatically pauses when a category is actively selected, or on hover/focus/touch.
 * - Respects reduced motion preferences.
 */
export function CategoryCarousel({
  items,
  direction,
  selected,
  makeLink,
  allLink,
  allLabel,
  label,
}: {
  items: CategoryBubble[];
  direction: "rtl" | "ltr";
  selected?: string;
  makeLink: (slug: string) => LinkSpec;
  allLink: LinkSpec;
  title?: string;
  allLabel: string;
  label: string;
}) {
  const isSelectedActive = !!selected && items.some((i) => i.slug === selected);
  const allActive = !selected;
  const doubled = [...items, ...items];

  return (
    <div className="relative flex items-center gap-2 py-1.5" role="region" aria-label={label}>
      {/* Stationary "All" circular control */}
      <div className="relative z-10 flex w-14 shrink-0 flex-col items-center gap-1 bg-background py-1">
        <Link
          to={allLink.to as never}
          search={allLink.search as never}
          aria-label={allLabel}
          aria-pressed={allActive}
          className={`grid size-12 place-items-center rounded-full border-2 transition-all focus-visible:outline-2 focus-visible:outline-ring ${
            allActive
              ? "border-primary bg-primary text-primary-foreground shadow-glow"
              : "border-primary/40 bg-card text-primary hover:border-primary"
          }`}
        >
          <LayoutGrid className="size-5" />
        </Link>
        <span
          className={`w-full truncate text-center text-[10px] font-semibold leading-tight ${
            allActive ? "text-primary" : "text-muted-foreground"
          }`}
        >
          {allLabel}
        </span>
      </div>

      {/* Moving categories track with clipped viewport & edge masks */}
      {items.length > 0 && (
        <div
          className="marquee relative min-w-0 flex-1 overflow-hidden"
          style={{
            ["--marquee-dir" as string]: direction === "rtl" ? "normal" : "reverse",
            WebkitMaskImage: "linear-gradient(to right, transparent 0, black 12px, black calc(100% - 12px), transparent 100%)",
            maskImage: "linear-gradient(to right, transparent 0, black 12px, black calc(100% - 12px), transparent 100%)",
          }}
        >
          <div
            className="marquee-track flex w-max items-start gap-3 py-1 pr-3"
            style={{
              animationPlayState: isSelectedActive ? "paused" : undefined,
            }}
          >
            {doubled.map((c, i) => {
              const active = selected === c.slug;
              const link = makeLink(c.slug);
              const img = publicMediaUrl(c.image_path, "thumb");
              const isDuplicate = i >= items.length;

              return (
                <Link
                  key={`${c.slug}-${i}`}
                  to={link.to as never}
                  search={link.search as never}
                  aria-hidden={isDuplicate}
                  aria-pressed={active}
                  tabIndex={isDuplicate ? -1 : 0}
                  className="group flex w-14 shrink-0 flex-col items-center gap-1 focus-visible:outline-2 focus-visible:outline-ring"
                >
                  <span
                    className={`grid size-12 place-items-center overflow-hidden rounded-full border-2 transition-all ${
                      active
                        ? "border-primary bg-primary/20 text-primary shadow-glow ring-2 ring-primary ring-offset-2 ring-offset-background"
                        : "border-primary/30 bg-card text-primary/70 hover:border-primary/60"
                    }`}
                  >
                    {img ? (
                      <img
                        src={img}
                        alt={c.name}
                        loading="lazy"
                        decoding="async"
                        className="h-full w-full object-cover"
                      />
                    ) : (
                      c.icon ?? <Grid2X2 className="size-5" strokeWidth={1.5} />
                    )}
                  </span>
                  <span
                    className={`w-full truncate text-center text-[10px] font-semibold leading-tight ${
                      active ? "font-bold text-primary" : "text-muted-foreground group-hover:text-foreground"
                    }`}
                  >
                    {c.name}
                  </span>
                </Link>
              );
            })}
          </div>
        </div>
      )}
    </div>
  );
}
