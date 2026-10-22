import { useEffect, useId, useRef, useState } from 'react';
import { ChevronLeft, ChevronRight, Layers, Sparkles } from 'lucide-react';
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
  badge: string;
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
      badge: 'Original Product',
    });
  }

  validChildren.forEach((c, idx) => {
    rotationItems.push({
      key: `child-${c.id}`,
      type: 'child',
      id: c.id,
      title: c.title,
      imagePath: c.primaryPath!,
      price: c.price,
      slug: c.slug,
      badge: `Child Product #${idx + 1}`,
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
        title: m.caption || `${originalProduct.title} (View ${idx + 2})`,
        imagePath: m.path,
        badge: 'Gallery View',
      });
    });

  const [activeIndex, setActiveIndex] = useState(0);
  const [isPaused, setIsPaused] = useState(false);
  const resumeTimer = useRef<NodeJS.Timeout | null>(null);

  const totalItems = rotationItems.length;
  const currentItem = rotationItems[activeIndex] ?? rotationItems[0];

  // Automatic cycling: rotates through child products and returns to original
  useEffect(() => {
    if (totalItems <= 1 || isPaused) return;

    const interval = setInterval(() => {
      setActiveIndex(prev => (prev + 1) % totalItems);
    }, autoRotateIntervalMs);

    return () => clearInterval(interval);
  }, [totalItems, isPaused, autoRotateIntervalMs]);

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
      {/* Main image display with smooth transition */}
      <div className="relative aspect-square w-full overflow-hidden rounded-2xl border bg-card shadow-sm">
        <img
          key={currentItem.key}
          src={currentUrl ?? ''}
          alt={currentItem.title}
          className="size-full object-cover transition-opacity duration-300 motion-reduce:transition-none"
        />

        {/* Status / Category Badge */}
        <div className="absolute left-3 top-3 flex items-center gap-1.5 rounded-full bg-background/85 px-3 py-1 text-xs font-bold backdrop-blur-md shadow-sm border border-border/50">
          {currentItem.type === 'child' ? (
            <Layers className="size-3.5 text-primary" />
          ) : (
            <Sparkles className="size-3.5 text-primary" />
          )}
          <span>{currentItem.badge}</span>
          {currentItem.type === 'child' && (
            <span className="truncate max-w-[140px] text-muted-foreground font-medium">
              · {currentItem.title}
            </span>
          )}
        </div>

        {/* Carousel Prev/Next Buttons */}
        {totalItems > 1 && (
          <>
            <button
              type="button"
              onClick={prevItem}
              aria-label="Previous product image"
              className="absolute left-2.5 top-1/2 -translate-y-1/2 grid size-9 place-items-center rounded-full bg-background/80 text-foreground backdrop-blur-sm transition-all hover:bg-background hover:scale-105 shadow-sm border border-border/50"
            >
              <ChevronLeft className="size-5" />
            </button>
            <button
              type="button"
              onClick={nextItem}
              aria-label="Next product image"
              className="absolute right-2.5 top-1/2 -translate-y-1/2 grid size-9 place-items-center rounded-full bg-background/80 text-foreground backdrop-blur-sm transition-all hover:bg-background hover:scale-105 shadow-sm border border-border/50"
            >
              <ChevronRight className="size-5" />
            </button>
          </>
        )}

        {/* Rotation indicator dots */}
        {totalItems > 1 && (
          <div className="absolute bottom-3 left-1/2 -translate-x-1/2 flex items-center gap-1.5 rounded-full bg-black/40 px-2.5 py-1 backdrop-blur-sm">
            {rotationItems.map((item, idx) => (
              <button
                key={item.key}
                type="button"
                onClick={() => selectItem(idx)}
                aria-label={`Show ${item.badge}`}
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

      {/* Two explicit thumbnail sections: Original Products & Child Products */}
      <div className="space-y-3">
        {/* SECTION 1: Original Product Thumbnails */}
        <div>
          <div className="mb-1.5 flex items-center justify-between text-xs font-bold uppercase tracking-wider text-muted-foreground">
            <span className="flex items-center gap-1">
              <Sparkles className="size-3 text-primary" /> Original Product
            </span>
            {currentItem.type === 'original' && (
              <span className="text-[10px] text-primary lowercase font-normal">Active view</span>
            )}
          </div>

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
        </div>

        {/* SECTION 2: Child Products Thumbnails (ONIKS 365 pattern) */}
        {validChildren.length > 0 && (
          <div className="pt-2 border-t border-border/60">
            <div className="mb-1.5 flex items-center justify-between text-xs font-bold uppercase tracking-wider text-muted-foreground">
              <span className="flex items-center gap-1">
                <Layers className="size-3 text-primary" /> Child Products ({validChildren.length})
              </span>
              <span className="text-[10px] font-normal lowercase text-muted-foreground">
                Cycles automatically
              </span>
            </div>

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
                      aria-label={`Select child product ${item.title}`}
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
