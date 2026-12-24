import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { CART_SELECT, mapCartItemRow } from '@/lib/cart.functions';
import { validateVideoMagicBytes } from '@/lib/media-policy';

function readRepo(rel: string): string {
  return fs.readFileSync(path.resolve(process.cwd(), rel), 'utf8');
}

describe('Production hardening invariants', () => {
  it('uses explicit PostgREST FK hints on multi-relationship seller embeds', () => {
    expect(CART_SELECT).toContain('seller:sellers!listings_seller_id_fkey');
    expect(CART_SELECT).toContain('listing_media(role,media:media_assets(storage_path,kind))');

    const publicFns = readRepo('src/lib/public.functions.ts');
    expect(publicFns).toContain('seller:sellers!services_seller_id_fkey!inner');
    expect(publicFns).toContain('seller:sellers!services_seller_id_fkey(');

    const adminListings = readRepo('src/components/AdminListings.tsx');
    expect(adminListings).toContain('listings_seller_id_fkey');
    expect(adminListings).toContain('services_seller_id_fkey');
  });

  it('prefers primary or image media over videos in cart rows and shows error retry UI on failure', () => {
    const rowWithVideoFirst = {
      id: 'ci-1',
      quantity: 2,
      listing_id: 'l-1',
      listing: {
        id: 'l-1',
        slug: 'door-slug',
        title: 'Security Door',
        amount: 85000,
        currency_code: 'NGN',
        price_unit: 'piece',
        is_starting_price: false,
        status: 'published',
        city: 'Abuja',
        state: 'FCT',
        seller_id: 's-1',
        listing_media: [
          { role: 'gallery', media: { storage_path: 'cloudinary/s-1/vid', kind: 'video' } },
          { role: 'gallery', media: { storage_path: 'cloudinary/s-1/img', kind: 'image' } },
        ],
        seller: {
          id: 's-1',
          whatsapp_e164: '+2348000000000',
          is_verified: true,
          storefronts: [{ display_name: 'Door Store', slug: 'door-store', city: 'Abuja', state: 'FCT' }],
        },
      },
    };
    const mapped = mapCartItemRow(rowWithVideoFirst);
    expect(mapped.primary_path).toBe('cloudinary/s-1/img');
    expect(mapped.seller_name).toBe('Door Store');

    const cartRoute = readRepo('src/routes/cart.tsx');
    expect(cartRoute).toContain('isError');
    expect(cartRoute).toContain('We could not load your cart right now.');
    expect(cartRoute).toContain('Try again');
  });

  it('accepts supported MP4/ISO/MOV/WebM video magic bytes and enforces product vs service video rules', () => {
    const mp4Iso6 = new Uint8Array([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6f, 0x36]); // ftyp iso6
    const movQt = new Uint8Array([0, 0, 0, 20, 0x66, 0x74, 0x79, 0x70, 0x71, 0x74, 0x20, 0x20]); // ftyp qt
    const webm = new Uint8Array([0x1a, 0x45, 0xdf, 0xa3, 0x01, 0x00]);
    const invalid = new Uint8Array([0x00, 0x01, 0x02, 0x03, 0x04, 0x05]);

    expect(validateVideoMagicBytes(mp4Iso6)).toBe(true);
    expect(validateVideoMagicBytes(movQt)).toBe(true);
    expect(validateVideoMagicBytes(webm)).toBe(true);
    expect(validateVideoMagicBytes(invalid)).toBe(false);

    const mediaFns = readRepo('src/lib/media.functions.ts');
    expect(mediaFns).not.toContain('Upgrade your plan to add videos');
    expect(mediaFns).toContain('MAX_PRODUCT_VIDEOS = 2');
    expect(mediaFns).toContain('MAX_SERVICE_VIDEOS = 3');
    expect(mediaFns).toContain('cleanupUploadedOrphan');

    const serviceStudio = readRepo('src/components/ServiceStudio.tsx');
    expect(serviceStudio).toContain('signedUrls');
    expect(serviceStudio).toContain('MAX_SERVICE_VIDEOS = 3');

    const gallery = readRepo('src/components/ListingMediaGallery.tsx');
    const vidThumbSection = gallery.slice(gallery.indexOf('{isVid ? ('), gallery.indexOf('Child Products Section'));
    expect(vidThumbSection).toContain('<video');
    expect(vidThumbSection).not.toContain('opacity-60');
  });

  it('attaches fetch timeouts on external integrations and removes unused showroom RPC from taxonomy loader', () => {
    expect(readRepo('src/lib/indexnow.server.ts')).toContain('AbortSignal.timeout');
    expect(readRepo('src/lib/mbs-seo.server.ts')).toContain('AbortSignal.timeout');
    expect(readRepo('src/lib/web-push.server.ts')).toContain('AbortSignal.timeout');
    expect(readRepo('src/lib/cloudinary.server.ts')).toContain('AbortSignal.timeout');

    const publicFns = readRepo('src/lib/public.functions.ts');
    const getTaxonomyBlock = publicFns.slice(
      publicFns.indexOf('export const getTaxonomyFn'),
      publicFns.indexOf('export function formatNumericSpecUnit'),
    );
    expect(getTaxonomyBlock).not.toContain('search_showrooms_v2');
  });

  it('includes SQL hardening migration for categories, media guards, CTE optimization, and refresh locks', () => {
    const sql = readRepo('supabase/migrations/20261224010500_production_hardening_cart_categories_videos_perf_refresh.sql');
    expect(sql).toContain('Engine-Powered Tools');
    expect(sql).toContain('Construction Machines');
    expect(sql).toContain('Agricultural Machines & Equipment');
    expect(sql).toContain('PRIMARY_VIDEO_FORBIDDEN');
    expect(sql).toContain('PRODUCT_IMAGE_REQUIRED_FIRST');
    expect(sql).toContain('active_promo_marks');
    expect(sql).toContain('pg_try_advisory_xact_lock');
    expect(sql).toContain('AFTER UPDATE OF status, refresh_interval_hours, tier_code');
  });

  it('resolves primary_media_kind on service discovery/search and plays videos inside ServiceCard', () => {
    const publicDb = readRepo('src/lib/public-db.server.ts');
    expect(publicDb).toContain('export async function resolveMediaKindsByPath');

    const publicFns = readRepo('src/lib/public.functions.ts');
    expect(publicFns).toContain('resolveMediaKindsByPath');
    expect(publicFns).toContain('primary_media_kind:');

    const searchFns = readRepo('src/lib/search.functions.ts');
    expect(searchFns).toContain('resolveMediaKindsByPath');
    expect(searchFns).toContain('primary_media_kind:');

    const searchRoute = readRepo('src/routes/search.tsx');
    expect(searchRoute).toContain("(s as any).primary_media_kind ?? 'image'");
    expect(searchRoute).toContain("(item.data as any).primary_media_kind ?? 'image'");
    expect(searchRoute).not.toContain("primary_media_kind: 'image'");

    const servicesRoute = readRepo('src/routes/services.tsx');
    expect(servicesRoute).toContain('s.primary_media_path ??');
    expect(servicesRoute).toContain('s.primary_media_kind ??');

    const serviceCard = readRepo('src/components/ServiceCard.tsx');
    expect(serviceCard).toContain('autoPlay');
    expect(serviceCard).toContain('video.defaultMuted = true');
  });

  it('triggers window.location.reload from shared PageErrorState and route error boundaries', () => {
    const pageErrorState = readRepo('src/components/PageErrorState.tsx');
    expect(pageErrorState).toContain('window.location.reload()');
    expect(pageErrorState).toContain('Reloading…');

    const indexRoute = readRepo('src/routes/index.tsx');
    expect(indexRoute).toContain('triggerPageReload()');
    expect(indexRoute).toContain('<PageErrorState');

    const rootRoute = readRepo('src/routes/__root.tsx');
    expect(rootRoute).toContain('triggerPageReload()');
    expect(rootRoute).toContain('<PageErrorState');

    const cartRoute = readRepo('src/routes/cart.tsx');
    expect(cartRoute).toContain('triggerPageReload()');
    expect(cartRoute).toContain('<PageErrorState');
  });
});
