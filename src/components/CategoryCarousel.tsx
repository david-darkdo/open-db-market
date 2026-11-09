import { Link } from "@tanstack/react-router";
import { Grid2X2, LayoutGrid } from "lucide-react";
import { type ReactNode, useRef, useEffect } from "react";
import { publicMediaUrl } from "@/lib/format";

export type CategoryBubble = {
  name: string;
  slug: string;
  image_path?: string | null;
  icon?: ReactNode;
  active_count?: number;
};
export type LinkSpec = { to: string; search?: Record<string, string> };

/**
 * Category Carousel:
 * - Stationary "All" circular button on the left (z-10, no bleed-through).
 * - Seamlessly moving category bubbles (never permanently freezes when a category is selected).
 * - RTL for product categories, LTR for service categories.
 * - Manual drag/swipe in both directions (pointer & touch) with seamless auto-resuming.
 * - Avoids accidental clicks while dragging.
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
  onSelect,
  onSelectAll,
}: {
  items: CategoryBubble[];
  direction: "rtl" | "ltr";
  selected?: string;
  makeLink: (slug: string) => LinkSpec;
  allLink: LinkSpec;
  title?: string;
  allLabel: string;
  label: string;
  onSelect?: (slug: string) => void;
  onSelectAll?: () => void;
}) {
  const allActive = !selected;
  const doubled = [...items, ...items];

  const trackRef = useRef<HTMLDivElement>(null);
  const dragStateRef = useRef<{
    startX: number;
    initialX: number;
    hasMoved: boolean;
    isDragging: boolean;
  } | null>(null);
  const suppressClickRef = useRef(false);
  const resumeTimerRef = useRef<number | null>(null);

  useEffect(() => {
    return () => {
      if (resumeTimerRef.current) {
        clearTimeout(resumeTimerRef.current);
      }
    };
  }, []);

  const handlePointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    // Only handle primary pointer (left click or touch)
    if (e.button !== 0 && e.pointerType === "mouse") return;
    const track = trackRef.current;
    if (!track) return;

    if (resumeTimerRef.current) {
      clearTimeout(resumeTimerRef.current);
      resumeTimerRef.current = null;
    }

    try {
      const computed = window.getComputedStyle(track);
      const matrix = new DOMMatrixReadOnly(computed.transform);
      const currentX = matrix.m41;

      dragStateRef.current = {
        startX: e.clientX,
        initialX: currentX,
        hasMoved: false,
        isDragging: true,
      };

      (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    } catch {
      // Fallback if matrix calculation is unavailable
    }
  };

  const handlePointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    const state = dragStateRef.current;
    if (!state?.isDragging) return;
    const track = trackRef.current;
    if (!track) return;

    const dx = e.clientX - state.startX;

    if (!state.hasMoved) {
      if (Math.abs(dx) > 6) {
        state.hasMoved = true;
        suppressClickRef.current = true;
        track.style.animation = "none";
      } else {
        return;
      }
    }

    const halfWidth = track.scrollWidth / 2;
    if (halfWidth <= 0) return;

    const targetX = state.initialX + dx;
    let normX = targetX % halfWidth;
    if (normX > 0) normX -= halfWidth;

    track.style.transform = `translateX(${normX}px)`;
  };

  const handlePointerUpOrCancel = (e: React.PointerEvent<HTMLDivElement>) => {
    const state = dragStateRef.current;
    if (!state) return;

    try {
      if ((e.currentTarget as HTMLElement).hasPointerCapture(e.pointerId)) {
        (e.currentTarget as HTMLElement).releasePointerCapture(e.pointerId);
      }
    } catch {
      // Ignore
    }

    if (state.hasMoved) {
      suppressClickRef.current = true;
      setTimeout(() => {
        suppressClickRef.current = false;
      }, 250);

      const track = trackRef.current;
      if (track) {
        const halfWidth = track.scrollWidth / 2;
        try {
          const computed = window.getComputedStyle(track);
          const matrix = new DOMMatrixReadOnly(computed.transform);
          const currentX = matrix.m41;
          let normX = currentX % halfWidth;
          if (normX > 0) normX -= halfWidth;

          // Resume marquee animation after 1200ms even if a category is currently selected
          resumeTimerRef.current = window.setTimeout(() => {
            if (!trackRef.current) return;
            const hw = trackRef.current.scrollWidth / 2;
            if (hw <= 0) return;

            let delaySeconds = 0;
            if (direction === "rtl") {
              const fraction = -normX / hw;
              delaySeconds = -(fraction * 36);
            } else {
              const fraction = (hw + normX) / hw;
              delaySeconds = -(fraction * 36);
            }

            trackRef.current.style.transform = "";
            trackRef.current.style.animation = "";
            trackRef.current.style.animationDelay = `${delaySeconds.toFixed(3)}s`;
          }, 1200);
        } catch {
          // If transform inspection fails, reset animation
          track.style.transform = "";
          track.style.animation = "";
        }
      }
    }

    dragStateRef.current = null;
  };

  return (
    <div className="relative flex items-center gap-2 py-1.5" role="region" aria-label={label}>
      {/* Stationary "All" circular control */}
      <div className="relative z-10 flex w-14 shrink-0 flex-col items-center gap-1 bg-background py-1">
        {onSelectAll ? (
          <button
            type="button"
            onClick={onSelectAll}
            aria-label={allLabel}
            aria-pressed={allActive}
            className={`grid size-12 place-items-center rounded-full border-2 transition-all focus-visible:outline-2 focus-visible:outline-ring ${
              allActive
                ? "border-primary bg-primary text-primary-foreground shadow-glow"
                : "border-primary/40 bg-card text-primary hover:border-primary"
            }`}
          >
            <LayoutGrid className="size-5" />
          </button>
        ) : (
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
        )}
        <span
          className={`w-full truncate text-center text-[10px] font-semibold leading-tight ${
            allActive ? "text-primary" : "text-muted-foreground"
          }`}
        >
          {allLabel}
        </span>
      </div>

      {/* Moving categories track with clipped viewport, manual swipe/drag, & edge masks */}
      {items.length > 0 && (
        <div
          className="marquee relative min-w-0 flex-1 overflow-hidden select-none cursor-grab active:cursor-grabbing touch-pan-y"
          style={{
            ["--marquee-dir" as string]: direction === "rtl" ? "normal" : "reverse",
            WebkitMaskImage:
              "linear-gradient(to right, transparent 0, black 12px, black calc(100% - 12px), transparent 100%)",
            maskImage:
              "linear-gradient(to right, transparent 0, black 12px, black calc(100% - 12px), transparent 100%)",
          }}
          onPointerDown={handlePointerDown}
          onPointerMove={handlePointerMove}
          onPointerUp={handlePointerUpOrCancel}
          onPointerCancel={handlePointerUpOrCancel}
          onClickCapture={(e) => {
            if (suppressClickRef.current) {
              e.preventDefault();
              e.stopPropagation();
            }
          }}
        >
          <div
            ref={trackRef}
            className="marquee-track flex w-max items-start gap-3 py-1 pr-3"
          >
            {doubled.map((c, i) => {
              const active = selected === c.slug;
              const link = makeLink(c.slug);
              const img = publicMediaUrl(c.image_path, "thumb");
              const isDuplicate = i >= items.length;
              const isPopulated = (c.active_count ?? 0) > 0;

              const bubbleInner = (
                <>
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
                        draggable={false}
                        className="h-full w-full object-cover pointer-events-none select-none"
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
                </>
              );

              if (onSelect) {
                if (!isDuplicate && isPopulated) {
                  return (
                    <Link
                      key={`${c.slug}-${i}`}
                      to="/c/$category"
                      params={{ category: c.slug }}
                      onClick={(e) => {
                        if (!e.metaKey && !e.ctrlKey && !e.shiftKey && !e.altKey && e.button === 0) {
                          e.preventDefault();
                          onSelect(c.slug);
                        }
                      }}
                      aria-pressed={active}
                      draggable={false}
                      className="group flex w-14 shrink-0 flex-col items-center gap-1 focus-visible:outline-2 focus-visible:outline-ring select-none"
                    >
                      {bubbleInner}
                    </Link>
                  );
                }

                return (
                  <button
                    key={`${c.slug}-${i}`}
                    type="button"
                    onClick={() => onSelect(c.slug)}
                    aria-hidden={isDuplicate}
                    aria-pressed={active}
                    tabIndex={isDuplicate ? -1 : 0}
                    draggable={false}
                    className="group flex w-14 shrink-0 flex-col items-center gap-1 focus-visible:outline-2 focus-visible:outline-ring select-none"
                  >
                    {bubbleInner}
                  </button>
                );
              }

              return (
                <Link
                  key={`${c.slug}-${i}`}
                  to={link.to as never}
                  search={link.search as never}
                  aria-hidden={isDuplicate}
                  aria-pressed={active}
                  tabIndex={isDuplicate ? -1 : 0}
                  draggable={false}
                  className="group flex w-14 shrink-0 flex-col items-center gap-1 focus-visible:outline-2 focus-visible:outline-ring select-none"
                >
                  {bubbleInner}
                </Link>
              );
            })}
          </div>
        </div>
      )}
    </div>
  );
}
