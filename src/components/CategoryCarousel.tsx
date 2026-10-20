import { Link } from "@tanstack/react-router";
import { Grid2X2, LayoutGrid } from "lucide-react";
import type { ReactNode } from "react";
import { publicMediaUrl } from "@/lib/format";

export type CategoryBubble = { name: string; slug: string; image_path?: string | null; icon?: ReactNode };
type LinkSpec = { to: string; search?: Record<string, string> };

/**
 * Compact category belt: a stationary "All" circular control on the left, and a seamlessly
 * looping row of photographic category circles. direction 'rtl' moves right→left, 'ltr' left→right.
 * Pauses on hover/focus/touch and respects reduced motion (CSS in styles.css).
 */
export function CategoryCarousel({ items, direction, selected, makeLink, allLink, allLabel, label }: {
  items: CategoryBubble[]; direction: "rtl" | "ltr"; selected?: string;
  makeLink: (slug: string) => LinkSpec; allLink: LinkSpec; title?: string; allLabel: string; label: string;
}) {
  const doubled = [...items, ...items];
  const allActive = !selected || !items.some(i => i.slug === selected);
  return (
    <div className="flex items-start gap-2.5 py-1.5" role="region" aria-label={label}>
      <div className="flex w-14 shrink-0 flex-col items-center gap-1 py-1">
        <Link to={allLink.to as never} search={allLink.search as never} aria-label={allLabel}
          className={`grid size-12 place-items-center rounded-full border-2 transition-colors focus-visible:outline-2 focus-visible:outline-ring ${allActive ? "border-primary bg-primary text-primary-foreground shadow-glow" : "border-primary/40 bg-card text-primary hover:border-primary"}`}>
          <LayoutGrid className="size-5" />
        </Link>
        <span className={`w-full truncate text-center text-[10px] font-semibold leading-tight ${allActive ? "text-primary" : "text-muted-foreground"}`}>{allLabel}</span>
      </div>
      {items.length > 0 && (
        <div className="marquee relative min-w-0 flex-1 overflow-hidden" style={{ ["--marquee-dir" as string]: direction === "rtl" ? "normal" : "reverse" }}>
          <div className="marquee-track flex w-max items-start gap-3 py-1 pr-3">
            {doubled.map((c, i) => {
              const active = selected === c.slug;
              const link = makeLink(c.slug);
              const img = publicMediaUrl(c.image_path, "thumb");
              return (
                <Link key={`${c.slug}-${i}`} to={link.to as never} search={link.search as never} aria-hidden={i >= items.length} tabIndex={i >= items.length ? -1 : 0}
                  className="flex w-14 shrink-0 flex-col items-center gap-1 focus-visible:outline-2 focus-visible:outline-ring">
                  <span className={`grid size-12 place-items-center overflow-hidden rounded-full border-2 transition-colors ${active ? "border-primary bg-primary/20 text-primary shadow-glow" : "border-primary/30 bg-card text-primary/70 hover:border-primary/60"}`}>
                    {img ? (
                      <img src={img} alt={c.name} loading="lazy" decoding="async" className="h-full w-full object-cover" />
                    ) : (
                      c.icon ?? <Grid2X2 className="size-5" strokeWidth={1.5} />
                    )}
                  </span>
                  <span className={`w-full truncate text-center text-[10px] font-semibold leading-tight ${active ? "text-primary" : "text-muted-foreground"}`}>{c.name}</span>
                </Link>
              );
            })}
          </div>
        </div>
      )}
    </div>
  );
}
