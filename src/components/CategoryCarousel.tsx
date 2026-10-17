import { Link } from "@tanstack/react-router";
import { Grid2X2, LayoutGrid } from "lucide-react";
import type { ReactNode } from "react";

export type CategoryBubble = { name: string; slug: string; icon?: ReactNode };
type LinkSpec = { to: string; search?: Record<string, string> };

/**
 * Compact category belt: a fixed label + "All" control on the left, and a seamlessly
 * looping row of category bubbles. direction 'rtl' moves right→left, 'ltr' left→right.
 * Pauses on hover/focus/touch and respects reduced motion (CSS in styles.css).
 */
export function CategoryCarousel({ items, direction, selected, makeLink, allLink, title, allLabel, label }: {
  items: CategoryBubble[]; direction: "rtl" | "ltr"; selected?: string;
  makeLink: (slug: string) => LinkSpec; allLink: LinkSpec; title: string; allLabel: string; label: string;
}) {
  const doubled = [...items, ...items];
  const allActive = !selected || !items.some(i => i.slug === selected);
  return (
    <div className="flex items-stretch gap-2 border-b border-border/60 py-1.5" role="region" aria-label={label}>
      <div className="flex shrink-0 flex-col items-center justify-center gap-1 pr-1">
        <span className="text-[10px] font-extrabold uppercase tracking-wider text-foreground">{title}</span>
        <Link to={allLink.to as never} search={allLink.search as never} aria-label={allLabel}
          className={`grid size-12 place-items-center rounded-full border-2 border-primary shadow-glow ${allActive ? "bg-primary text-primary-foreground" : "bg-primary/90 text-primary-foreground"}`}>
          <LayoutGrid className="size-5" />
        </Link>
        <span className="text-[9px] font-bold text-primary">{allLabel}</span>
      </div>
      {items.length > 0 && (
        <div className="marquee relative min-w-0 flex-1 overflow-hidden" style={{ ["--marquee-dir" as string]: direction === "rtl" ? "normal" : "reverse" }}>
          <div className="marquee-track flex w-max items-start gap-3 py-1 pr-3">
            {doubled.map((c, i) => {
              const active = selected === c.slug; const link = makeLink(c.slug);
              return (
                <Link key={`${c.slug}-${i}`} to={link.to as never} search={link.search as never} aria-hidden={i >= items.length} tabIndex={i >= items.length ? -1 : 0}
                  className="flex w-14 shrink-0 flex-col items-center gap-1 focus-visible:outline-2 focus-visible:outline-ring">
                  <span className={`grid size-12 place-items-center overflow-hidden rounded-full border transition-colors ${active ? "border-primary bg-primary/20 text-primary" : "border-primary/30 bg-card text-primary/70"}`}>
                    {c.icon ?? <Grid2X2 className="size-5" strokeWidth={1.5} />}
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
