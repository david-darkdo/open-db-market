import { useEffect, useId, useRef, useState } from 'react';
import { ChevronLeft, ChevronRight, X } from 'lucide-react';
import { publicMediaUrl } from '@/lib/format';
import { cn } from '@/lib/utils';

export type ChildProductItem = {
  id: string;
  slug: string;
  title: string;
  price?: string | null;
  primaryPath?: string | null;
};

export type GalleryMediaItem = {
  path: string;
  role: string;
  caption?: string | null;
};

type Props = {
  originalProduct: {
    id: string;
    title: string;
    price?: string | null;
    primaryPath?: string | null;
    galleryMedia?: GalleryMediaItem[];
  };
  childProducts?: ChildProductItem[];
  autoRotateIntervalMs?: number;
};

type DisplayItem = {
  key: string;
  type: 'original' | 'child' | 'gallery';
  id: string;
  title: string;
  imagePath: string;
  price?: string | null;
  slug?: string;
};

export function ProductGallery({
  originalProduct,
  childProducts = [],
  autoRotateIntervalMs = 4000,
}: Props) {
  const compId = useId();

  // Filter valid child products that have images
  const validChildren = childProducts.filter(c => Boolean(c.primaryPath));
  const primaryPath = originalProduct.primaryPath || originalProduct.galleryMedia?.find(m => m.role === 'primary')?.path;

  // Build the unified rotation sequence:
  // Starts with the Original Product, then cycles through Child Products,
  // then any additional gallery media, and wraps back to Original.
  const rotationItems: DisplayItem[] = [];

  if (primaryPath) {
    rotationItems.push({
      key: `orig-${originalProduct.id}`,
      type: 'original',
      id: originalProduct.id,
      title: originalProduct.title,
      imagePath: primaryPath,
      price: originalProduct.price,
    });
  }

  validChildren.forEach(c => {
    rotationItems.push({
      key: `child-${c.id}`,
      type: 'child',
      id: c.id,
      title: c.title,
      imagePath: c.primaryPath!,
      price: c.price,
      slug: c.slug,
    });
  });

  // Additional gallery media for the original product
  (originalProduct.galleryMedia || [])
    .filter(m => m.role !== 'primary' && m.path && m.path !== primaryPath)
    .forEach((m, idx) => {
      rotationItems.push({
        key: `gal-${m.path}`,
        type: 'gallery',
        id: m.path,
        title: m.caption || `${originalProduct.title} (${idx + 2})`,
        imagePath: m.path,
      });
    });

  const [activeIndex, setActiveIndex] = useState(0);
  const [isPaused, setIsPaused] = useState(false);
  const [isImageViewerOpen, setIsImageViewerOpen] = useState(false);
  const resumeTimer = useRef<NodeJS.Timeout | null>(null);

  const totalItems = rotationItems.length;
  const currentItem = rotationItems[activeIndex] ?? rotationItems[0];

  // Automatic cycling: show the primary product for 3 seconds,
  // then move between subsequent gallery/child images every 2 seconds.
  // A timeout is used because the delay depends on the currently displayed item.
  useEffect(() => {
    if (totalItems <= 1 || isPaused) return;

    const delay = activeIndex === 0 ? 3000 : 2000;
    const timeout = setTimeout(() => {
      setActiveIndex(prev => (prev + 1) % totalItems);
    }, delay);

    return () => clearTimeout(timeout);
  }, [activeIndex, totalItems, isPaused]);

  // Keep the page in place while the full-screen image viewer is open.
  useEffect(() => {
    if (!isImageViewerOpen) return;
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') setIsImageViewerOpen(false);
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => {
      document.body.style.overflow = previousOverflow;
      window.removeEventListener('keydown', handleKeyDown);
    };
  }, [isImageViewerOpen]);

  // Cleanup resume timer on unmount
  useEffect(() => {
    return () => {
      if (resumeTimer.current) clearTimeout(resumeTimer.current);
    };
  }, []);

  const selectItem = (index: number) => {
    setActiveIndex(index);
    // Pause auto-rotation temporarily so the user can inspect the selection
    setIsPaused(true);
    if (resumeTimer.current) clearTimeout(resumeTimer.current);
    resumeTimer.current = setTimeout(() => {
      setIsPaused(false);
    }, autoRotateIntervalMs * 2);
  };

  const nextItem = () => {
    if (totalItems <= 1) return;
    selectItem((activeIndex + 1) % totalItems);
  };

  const prevItem = () => {
    if (totalItems <= 1) return;
    selectItem((activeIndex - 1 + totalItems) % totalItems);
  };

  if (!currentItem) {
    return (
      <div className="aspect-square w-full rounded-2xl border bg-secondary/20 grid place-items-center text-sm text-muted-foreground">
        No product image available
      </div>
    );
  }

  const currentUrl = publicMediaUrl(currentItem.imagePath);

  return (
    <div
      className="space-y-4"
      aria-label="Product image gallery"
      onMouseEnter={() => setIsPaused(true)}
      onMouseLeave={() => setIsPaused(false)}
    >
      {/* Main hero image display with smooth transition */}
      <div className="relative aspect-square w-full overflow-hidden rounded-2xl border bg-card shadow-sm">
        <button
          type="button"
          onClick={() => setIsImageViewerOpen(true)}
          aria-label={`View full image: ${currentItem.title}`}
          className="absolute inset-0 z-0 size-full cursor-zoom-in"
        >
          <img
            key={currentItem.key}
            src={currentUrl ?? ''}
            alt={currentItem.title}
            className="size-full object-cover transition-opacity duration-300 motion-reduce:transition-none"
          />
        </button>

        {/* Rotation indicator dots */}
        {totalItems > 1 && (
          <div className="absolute bottom-3 left-1/2 -translate-x-1/2 flex items-center gap-1.5 rounded-full bg-black/40 px-2.5 py-1 backdrop-blur-sm">
            {rotationItems.map((item, idx) => (
              <button
                key={item.key}
                type="button"
                onClick={() => selectItem(idx)}
                aria-label={`Show image ${idx + 1}`}
                className={cn(
                  'h-1.5 rounded-full transition-all',
                  idx === activeIndex
                    ? 'w-5 bg-primary'
                    : 'w-1.5 bg-white/60 hover:bg-white'
                )}
              />
            ))}
          </div>
        )}
      </div>

      {isImageViewerOpen && (
        <div
          className="fixed inset-0 z-[100] flex items-center justify-center bg-zinc-950/95 p-3 backdrop-blur-sm sm:p-6"
          role="dialog"
          aria-modal="true"
          aria-label={`Full-size image: ${currentItem.title}`}
          onClick={() => setIsImageViewerOpen(false)}
        >
          <button
            type="button"
            onClick={() => setIsImageViewerOpen(false)}
            aria-label="Close full-size image"
            className="absolute right-4 top-4 z-10 grid size-11 place-items-center rounded-full border border-white/20 bg-white/10 text-white shadow-lg transition hover:bg-white/20 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white"
          >
            <X className="size-6" />
          </button>
          {totalItems > 1 && (
            <>
              <button
                type="button"
                onClick={event => { event.stopPropagation(); prevItem(); }}
                aria-label="Previous product image"
                className="absolute left-3 top-1/2 z-10 grid size-11 -translate-y-1/2 place-items-center rounded-full border border-white/20 bg-white/10 text-white shadow-lg backdrop-blur-sm transition hover:bg-white/20 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white sm:left-6"
              >
                <ChevronLeft className="size-6" />
              </button>
              <button
                type="button"
                onClick={event => { event.stopPropagation(); nextItem(); }}
                aria-label="Next product image"
                className="absolute right-3 top-1/2 z-10 grid size-11 -translate-y-1/2 place-items-center rounded-full border border-white/20 bg-white/10 text-white shadow-lg backdrop-blur-sm transition hover:bg-white/20 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white sm:right-6"
              >
                <ChevronRight className="size-6" />
              </button>
            </>
          )}
          <img
            src={currentUrl ?? ''}
            alt={currentItem.title}
            onClick={event => event.stopPropagation()}
            className="max-h-[calc(100dvh-2rem)] max-w-full select-none object-contain sm:max-h-[calc(100dvh-3rem)]"
          />
        </div>
      )}

      {/* Two explicit thumbnail sections: Section 1 (Current listing views) & Section 2 (Child Products) */}
      <div className="space-y-3">
        {/* SECTION 1: Original Product Thumbnails */}
        <div className="flex flex-wrap gap-2">
          {rotationItems
            .map((item, idx) => ({ item, idx }))
            .filter(({ item }) => item.type === 'original' || item.type === 'gallery')
            .map(({ item, idx }) => {
              const isSelected = activeIndex === idx;
              const thumbUrl = publicMediaUrl(item.imagePath);
              return (
                <button
                  key={item.key}
                  type="button"
                  onClick={() => selectItem(idx)}
                  aria-label={`Select ${item.title}`}
                  className={cn(
                    'relative size-16 overflow-hidden rounded-xl border-2 transition-all',
                    isSelected
                      ? 'border-primary ring-2 ring-primary/30 scale-105'
                      : 'border-border/80 opacity-70 hover:opacity-100 hover:border-primary/50'
                  )}
                >
                  <img src={thumbUrl ?? ''} alt="" className="size-full object-cover" />
                </button>
              );
            })}
        </div>

        {/* SECTION 2: Child Products Thumbnails */}
        {validChildren.length > 0 && (
          <div className="pt-2 border-t border-border/60">
            <div className="grid grid-cols-4 gap-2 sm:grid-cols-5">
              {rotationItems
                .map((item, idx) => ({ item, idx }))
                .filter(({ item }) => item.type === 'child')
                .map(({ item, idx }) => {
                  const isSelected = activeIndex === idx;
                  const thumbUrl = publicMediaUrl(item.imagePath);
                  return (
                    <button
                      key={item.key}
                      type="button"
                      onClick={() => selectItem(idx)}
                      title={item.title}
                      aria-label={`Select ${item.title}`}
                      className={cn(
                        'group relative flex flex-col overflow-hidden rounded-xl border-2 p-0.5 transition-all text-left',
                        isSelected
                          ? 'border-primary ring-2 ring-primary/30 scale-105 bg-primary/5'
                          : 'border-border/80 opacity-75 hover:opacity-100 hover:border-primary/60'
                      )}
                    >
                      <div className="aspect-square w-full overflow-hidden rounded-lg">
                        <img
                          src={thumbUrl ?? ''}
                          alt={item.title}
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
