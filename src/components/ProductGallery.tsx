import { ListingMediaGallery, type MediaGalleryItem } from '@/components/ListingMediaGallery';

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
  kind?: 'image' | 'video' | string;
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

export function ProductGallery({
  originalProduct,
  childProducts = [],
  autoRotateIntervalMs = 4000,
}: Props) {
  const primaryPath = originalProduct.primaryPath || originalProduct.galleryMedia?.find(m => m.role === 'primary')?.path;
  const items: MediaGalleryItem[] = [];

  if (primaryPath) {
    items.push({
      key: `orig-${originalProduct.id}`,
      type: 'original',
      id: originalProduct.id,
      title: originalProduct.title,
      path: primaryPath,
      price: originalProduct.price ?? null,
      kind: originalProduct.galleryMedia?.find(m => m.path === primaryPath)?.kind ?? 'image',
    });
  }

  (originalProduct.galleryMedia || [])
    .filter(m => m.role !== 'primary' && m.path && m.path !== primaryPath)
    .forEach((m, idx) => {
      items.push({
        key: `gal-${m.path}`,
        type: 'gallery',
        id: m.path,
        title: m.caption || `${originalProduct.title} (${idx + 2})`,
        path: m.path,
        kind: m.kind ?? 'image',
      });
    });

  const childItems: MediaGalleryItem[] = childProducts
    .filter(c => Boolean(c.primaryPath))
    .map(c => ({
      key: `child-${c.id}`,
      type: 'child',
      id: c.id,
      title: c.title,
      path: c.primaryPath!,
      price: c.price ?? null,
      slug: c.slug,
      kind: 'image',
    }));

  return (
    <ListingMediaGallery
      items={items}
      childItems={childItems}
      autoRotate={true}
      autoRotateIntervalMs={autoRotateIntervalMs}
      ariaLabel="Product image gallery"
    />
  );
}
