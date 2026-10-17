import { Link } from "@tanstack/react-router";
import { Grid2X2 } from "lucide-react";
import type { ReactNode } from "react";

export type CategoryBubble = { name: string; slug: string; icon?: ReactNode };

/**
 * Compact, seamlessly looping category bubble row.
 * direction 'right' = product categories, 'left' = service categories.
 * Pauses on hover/focus/touch and respects reduced-motion (CSS in styles.css).
 */
export function CategoryCarousel({
  items,
  direction,
  selected,
  makeLink,
  label,
}: {
  items: CategoryBubble[];
  direction: "left" | "right";
  selected?: string;
  makeLink: (slug: string) => { to: string; search?: Record<string, string> };
  label: string;
}) {
  if (!items.length) return null;
  const doubled = [...items, ...items];
  return (
    <div
      className="marquee group relative overflow-hidden"
      role="region"
      aria-label={label}
      style={{ ["--marquee-dir" as string]: direction === "right" ? "normal" : "reverse" }}
    >
      <div className="marquee-track flex w-max items-start gap-4 py-2 pr-4">
        {doubled.map((c, i) => {
          const active = selected === c.slug;
          const link = makeLink(c.slug);
          return (
            <Link
              key={`${c.slug}-${i}`}
              to={link.to as never}
              search={link.search as never}
              aria-hidden={i >= items.length}
              tabIndex={i >= items.length ? -1 : 0}
              className="flex w-16 shrink-0 flex-col items-center gap-1.5 focus-visible:outline-2 focus-visible:outline-ring"
            >
              <span
                className={`grid size-14 place-items-center overflow-hidden rounded-full border-2 transition-colors ${
                  active ? "border-primary bg-primary text-primary-foreground" : "border-border bg-card text-muted-foreground"
                }`}
              >
                {c.icon ?? <Grid2X2 className="size-6" strokeWidth={1.5} />}
              </span>
              <span className={`w-full truncate text-center text-[10px] font-semibold leading-tight ${active ? "text-primary" : "text-muted-foreground"}`}>
                {c.name}
              </span>
            </Link>
          );
        })}
      </div>
    </div>
  );
}
