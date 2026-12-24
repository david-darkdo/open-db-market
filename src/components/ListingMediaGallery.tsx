import { useEffect, useId, useRef, useState, useCallback } from "react";
import { ChevronLeft, ChevronRight, Video, X } from "lucide-react";
import { publicMediaUrl } from "@/lib/format";
import { cn } from "@/lib/utils";

export type MediaGalleryItem = {
  id: string;
  key: string;
  path: string;
  kind?: "image" | "video" | string;
  title?: string;
  caption?: string | null;
  role?: string;
  price?: string | null;
  slug?: string;
  type?: "original" | "child" | "gallery";
};

type Props = {
  items: MediaGalleryItem[];
  childItems?: MediaGalleryItem[];
  autoRotate?: boolean;
  autoRotateIntervalMs?: number;
  ariaLabel?: string;
};

/**
 * Shared media gallery and lightbox primitive used identically across
 * product and service detail pages.
 *
 * Supports mixed images and videos, smooth transitions, touch/swipe navigation,
 * keyboard controls, rotation dots, and full-screen dark viewer.
 */
export function ListingMediaGallery({
  items,
  childItems = [],
  autoRotate = false,
  autoRotateIntervalMs = 4000,
  ariaLabel = "Media gallery",
}: Props) {
  const compId = useId();

  // Combine primary/gallery items and child items into rotation list
  const rotationItems: MediaGalleryItem[] = [...items, ...childItems];
  const totalItems = rotationItems.length;

  const [activeIndex, setActiveIndex] = useState(0);
  const [isPaused, setIsPaused] = useState(false);
  const [isViewerOpen, setIsViewerOpen] = useState(false);
  const resumeTimer = useRef<NodeJS.Timeout | null>(null);

  // Touch swipe handling
  const touchStartX = useRef<number | null>(null);
  const touchEndX = useRef<number | null>(null);

  const currentItem = rotationItems[activeIndex] ?? rotationItems[0];
  const isCurrentVideo = currentItem?.kind === "video";

  const selectItem = useCallback((index: number) => {
    setActiveIndex(index);
    setIsPaused(true);
    if (resumeTimer.current) clearTimeout(resumeTimer.current);
    resumeTimer.current = setTimeout(() => {
      setIsPaused(false);
    }, autoRotateIntervalMs * 2);
  }, [autoRotateIntervalMs]);

  const nextItem = useCallback(() => {
    if (totalItems <= 1) return;
    selectItem((activeIndex + 1) % totalItems);
  }, [activeIndex, totalItems, selectItem]);

  const prevItem = useCallback(() => {
    if (totalItems <= 1) return;
    selectItem((activeIndex - 1 + totalItems) % totalItems);
  }, [activeIndex, totalItems, selectItem]);

  // Auto-cycling when enabled (e.g. for products with child variants)
  useEffect(() => {
    if (!autoRotate || totalItems <= 1 || isPaused || isViewerOpen) return;

    // Do not auto-advance if current item is a video
    if (isCurrentVideo) return;

    const delay = activeIndex === 0 ? 3500 : 2500;
    const timeout = setTimeout(() => {
      setActiveIndex((prev) => (prev + 1) % totalItems);
    }, delay);

    return () => clearTimeout(timeout);
  }, [autoRotate, activeIndex, totalItems, isPaused, isViewerOpen, isCurrentVideo]);

  // Keyboard navigation & body scroll lock when full-screen viewer is open
  useEffect(() => {
    if (!isViewerOpen) return;
    const prevOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";

    const handleKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") setIsViewerOpen(false);
      else if (e.key === "ArrowRight") nextItem();
      else if (e.key === "ArrowLeft") prevItem();
    };

    window.addEventListener("keydown", handleKeyDown);
    return () => {
      document.body.style.overflow = prevOverflow;
      window.removeEventListener("keydown", handleKeyDown);
    };
  }, [isViewerOpen, nextItem, prevItem]);

  // Touch event handlers for mobile swipe
  const handleTouchStart = (e: React.TouchEvent) => {
    touchStartX.current = e.targetTouches[0].clientX;
  };

  const handleTouchMove = (e: React.TouchEvent) => {
    touchEndX.current = e.targetTouches[0].clientX;
  };

  const handleTouchEnd = () => {
    if (touchStartX.current === null || touchEndX.current === null) return;
    const distance = touchStartX.current - touchEndX.current;
    const minSwipeDistance = 45;
    if (distance > minSwipeDistance) {
      nextItem();
    } else if (distance < -minSwipeDistance) {
      prevItem();
    }
    touchStartX.current = null;
    touchEndX.current = null;
  };

  useEffect(() => {
    return () => {
      if (resumeTimer.current) clearTimeout(resumeTimer.current);
    };
  }, []);

  if (!currentItem) {
    return (
      <div className="aspect-square w-full rounded-2xl border bg-secondary/20 grid place-items-center text-sm text-muted-foreground">
        No media available
      </div>
    );
  }

  const currentUrl = publicMediaUrl(currentItem.path);

  return (
    <div
      className="space-y-4"
      aria-label={ariaLabel}
      onMouseEnter={() => setIsPaused(true)}
      onMouseLeave={() => setIsPaused(false)}
    >
      {/* Main hero media display: aspect-square rounded-2xl border bg-card */}
      <div
        className="relative aspect-square w-full overflow-hidden rounded-2xl border bg-black shadow-sm"
        onTouchStart={handleTouchStart}
        onTouchMove={handleTouchMove}
        onTouchEnd={handleTouchEnd}
      >
        {isCurrentVideo ? (
          <div className="relative size-full bg-black">
            <video
              key={currentItem.key}
              controls
              playsInline
              src={currentUrl ?? ""}
              className="size-full object-contain"
            />
            {/* Click affordance to open fullscreen viewer */}
            <button
              type="button"
              onClick={() => setIsViewerOpen(true)}
              aria-label="Expand video to full screen"
              className="absolute right-3 top-3 z-10 rounded-lg bg-black/60 p-1.5 text-white backdrop-blur-xs hover:bg-black/80"
              title="Full screen viewer"
            >
              <svg className="size-4" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M4 8V4m0 0h4M4 4l5 5m11-1V4m0 0h-4m4 0l-5 5M4 16v4m0 0h4m-4 0l5-5m11 5l-5-5m5 5v-4m0 4h-4" />
              </svg>
            </button>
          </div>
        ) : (
          <button
            type="button"
            onClick={() => setIsViewerOpen(true)}
            aria-label={`View full size: ${currentItem.title || "image"}`}
            className="absolute inset-0 z-0 size-full cursor-zoom-in"
          >
            <img
              key={currentItem.key}
              src={currentUrl ?? ""}
              alt={currentItem.title || ""}
              className="size-full object-cover transition-opacity duration-300 motion-reduce:transition-none"
            />
          </button>
        )}

        {/* Rotation indicator dots */}
        {totalItems > 1 && (
          <div className="absolute bottom-3 left-1/2 -translate-x-1/2 flex items-center gap-1.5 rounded-full bg-black/50 px-2.5 py-1 backdrop-blur-sm z-10 pointer-events-auto">
            {rotationItems.map((item, idx) => (
              <button
                key={item.key}
                type="button"
                onClick={() => selectItem(idx)}
                aria-label={`Show asset ${idx + 1}`}
                className={cn(
                  "h-1.5 rounded-full transition-all",
                  idx === activeIndex
                    ? "w-5 bg-primary"
                    : "w-1.5 bg-white/60 hover:bg-white"
                )}
              />
            ))}
          </div>
        )}
      </div>

      {/* Full-Screen Dark Viewer */}
      {isViewerOpen && (
        <div
          className="fixed inset-0 z-[100] flex items-center justify-center bg-zinc-950/95 p-3 backdrop-blur-sm sm:p-6"
          role="dialog"
          aria-modal="true"
          aria-label={`Full-screen viewer: ${currentItem.title || "Media"}`}
          onClick={() => setIsViewerOpen(false)}
          onTouchStart={handleTouchStart}
          onTouchMove={handleTouchMove}
          onTouchEnd={handleTouchEnd}
        >
          {/* Close button */}
          <button
            type="button"
            onClick={() => setIsViewerOpen(false)}
            aria-label="Close full-screen viewer"
            className="absolute right-4 top-4 z-20 grid size-11 place-items-center rounded-full border border-white/20 bg-white/10 text-white shadow-lg transition hover:bg-white/20 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white"
          >
            <X className="size-6" />
          </button>

          {/* Previous / Next chevrons */}
          {totalItems > 1 && (
            <>
              <button
                type="button"
                onClick={(e) => {
                  e.stopPropagation();
                  prevItem();
                }}
                aria-label="Previous asset"
                className="absolute left-3 top-1/2 z-20 grid size-11 -translate-y-1/2 place-items-center rounded-full border border-white/20 bg-white/10 text-white shadow-lg backdrop-blur-sm transition hover:bg-white/20 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white sm:left-6"
              >
                <ChevronLeft className="size-6" />
              </button>
              <button
                type="button"
                onClick={(e) => {
                  e.stopPropagation();
                  nextItem();
                }}
                aria-label="Next asset"
                className="absolute right-3 top-1/2 z-20 grid size-11 -translate-y-1/2 place-items-center rounded-full border border-white/20 bg-white/10 text-white shadow-lg backdrop-blur-sm transition hover:bg-white/20 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white sm:right-6"
              >
                <ChevronRight className="size-6" />
              </button>
            </>
          )}

          {/* Media in Lightbox */}
          <div
            className="flex max-h-[calc(100dvh-2rem)] max-w-full items-center justify-center sm:max-h-[calc(100dvh-3rem)]"
            onClick={(e) => e.stopPropagation()}
          >
            {isCurrentVideo ? (
              <video
                key={currentItem.key}
                controls
                autoPlay
                playsInline
                src={currentUrl ?? ""}
                className="max-h-[calc(100dvh-4rem)] max-w-full rounded-lg bg-black object-contain shadow-2xl"
              />
            ) : (
              <img
                src={currentUrl ?? ""}
                alt={currentItem.title || ""}
                className="max-h-[calc(100dvh-2rem)] max-w-full select-none object-contain sm:max-h-[calc(100dvh-3rem)]"
              />
            )}
          </div>
        </div>
      )}

      {/* Thumbnails Section */}
      <div className="space-y-3">
        {/* Gallery / Primary Thumbnails */}
        <div className="flex flex-wrap gap-2">
          {rotationItems
            .map((item, idx) => ({ item, idx }))
            .filter(({ item }) => item.type !== "child")
            .map(({ item, idx }) => {
              const isSelected = activeIndex === idx;
              const thumbUrl = publicMediaUrl(item.path, "thumb");
              const isVid = item.kind === "video";

              return (
                <button
                  key={item.key}
                  type="button"
                  onClick={() => selectItem(idx)}
                  aria-label={`Select ${item.title || `Asset ${idx + 1}`}`}
                  className={cn(
                    "relative size-16 overflow-hidden rounded-xl border-2 transition-all shrink-0",
                    isSelected
                      ? "border-primary ring-2 ring-primary/30 scale-105"
                      : "border-border/80 opacity-70 hover:opacity-100 hover:border-primary/50"
                  )}
                >
                  {isVid ? (
                    <div className="relative size-full bg-black/80 flex items-center justify-center">
                      {thumbUrl && (
                        <video
                          src={thumbUrl}
                          muted
                          playsInline
                          preload="metadata"
                          aria-hidden="true"
                          className="pointer-events-none size-full object-cover opacity-75"
                        />
                      )}
                      <div className="absolute inset-0 grid place-items-center">
                        <Video className="size-5 text-white drop-shadow" />
                      </div>
                    </div>
                  ) : (
                    <img src={thumbUrl ?? ""} alt="" className="size-full object-cover" />
                  )}
                </button>
              );
            })}
        </div>

        {/* Child Products Section (if any, for product families) */}
        {childItems.length > 0 && (
          <div className="pt-2 border-t border-border/60">
            <div className="grid grid-cols-4 gap-2 sm:grid-cols-5">
              {rotationItems
                .map((item, idx) => ({ item, idx }))
                .filter(({ item }) => item.type === "child")
                .map(({ item, idx }) => {
                  const isSelected = activeIndex === idx;
                  const thumbUrl = publicMediaUrl(item.path, "thumb");
                  return (
                    <button
                      key={item.key}
                      type="button"
                      onClick={() => selectItem(idx)}
                      title={item.title}
                      aria-label={`Select ${item.title}`}
                      className={cn(
                        "group relative flex flex-col overflow-hidden rounded-xl border-2 p-0.5 transition-all text-left",
                        isSelected
                          ? "border-primary ring-2 ring-primary/30 scale-105 bg-primary/5"
                          : "border-border/80 opacity-75 hover:opacity-100 hover:border-primary/60"
                      )}
                    >
                      <div className="aspect-square w-full overflow-hidden rounded-lg">
                        <img
                          src={thumbUrl ?? ""}
                          alt={item.title || ""}
                          className="size-full object-cover transition group-hover:scale-105"
                        />
                      </div>
                      <p className="mt-1 truncate px-1 text-[10px] font-semibold text-foreground">
                        {item.title}
                      </p>
                    </button>
                  );
                })}
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
