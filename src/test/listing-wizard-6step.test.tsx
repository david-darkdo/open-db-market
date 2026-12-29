import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { ListingWizard, PRODUCT_CREATION_STEPS } from '@/components/ListingWizard';
import { setPendingProductMediaFiles } from '@/lib/pending-product-media';

const wizMocks = vi.hoisted(() => ({
  navigate: vi.fn(async () => undefined),
  rpc: vi.fn(),
  publishUpdate: vi.fn(),
  uploadListingPhoto: vi.fn(async () => ({ ok: true, mediaId: 'media-1', path: 'seller-1/cloudinary/p1' })),
}));

vi.mock('@tanstack/react-router', async () => {
  const actual = await vi.importActual<typeof import('@tanstack/react-router')>('@tanstack/react-router');
  return {
    ...actual,
    Link: ({ children, to, ...rest }: any) => <a href={to} {...rest}>{children}</a>,
    useNavigate: () => wizMocks.navigate,
  };
});

vi.mock('@/lib/coins', () => ({
  fetchSellerEnrichmentProgress: vi.fn(async () => null),
}));

vi.mock('@/components/LocationSelector', () => ({
  LocationSelector: ({ value, onChange }: any) => (
    <div data-testid="location-selector">
      <span>{value.country}</span>
      <button type="button" onClick={() => onChange({ ...value, country: 'NG' })}>Pick NG</button>
    </div>
  ),
  locationNames: () => ({ country: 'Nigeria', region: 'FCT', city: 'Abuja' }),
  useLocationReference: () => ({
    data: { countries: [{ code: 'NG', name: 'Nigeria', currency_code: 'NGN' }] },
  }),
}));

vi.mock('@/components/ImageEditor', () => ({
  ImageEditor: ({ file, allowTransformControls, onCancel, onConfirm }: any) => (
    <div data-testid="mock-image-editor" data-allow-transforms={String(allowTransformControls)}>
      <span>Editing {file.name}</span>
      {allowTransformControls && <button type="button">Rotate 90°</button>}
      <button
        type="button"
        onClick={() =>
          void onConfirm(new File([new Uint8Array(64)], 'cropped-photo.jpg', { type: 'image/jpeg', lastModified: 99 }))
        }
      >
        Save
      </button>
      <button type="button" onClick={onCancel}>Cancel crop</button>
    </div>
  ),
}));

vi.mock('@/lib/seller', async () => {
  const actual = await vi.importActual<typeof import('@/lib/seller')>('@/lib/seller');
  return {
    ...actual,
    signedUrls: vi.fn(async () => ({ 'seller-1/cloudinary/p1': 'https://cdn.example/p1.jpg' })),
    uploadListingPhoto: wizMocks.uploadListingPhoto,
  };
});

const CATEGORIES = [
  { id: 'cat-sanitary', niche_id: 'niche-1', name: 'Sanitary Ware', slug: 'sanitary-ware', is_active: true, sort_order: 1 },
];
const SUBCATEGORIES = [
  { id: 'sub-toilets', category_id: 'cat-sanitary', name: 'Toilets & Smart Closets', slug: 'toilets', is_active: true, sort_order: 1 },
  { id: 'sub-basins', category_id: 'cat-sanitary', name: 'Wash Basins', slug: 'basins', is_active: true, sort_order: 2 },
];
const FAMILIES = [
  { id: 'fam-wc', category_id: 'cat-sanitary', subcategory_id: 'sub-toilets', name: 'Water Closets', slug: 'water-closets', is_active: true, sort_order: 1 },
  { id: 'fam-seats', category_id: 'cat-sanitary', subcategory_id: 'sub-toilets', name: 'Toilet Seats', slug: 'toilet-seats', is_active: true, sort_order: 2 },
];
const ATTRS = [
  { id: 'a-mat', category_id: 'cat-sanitary', subcategory_id: 'sub-toilets', family_id: 'fam-wc', key: 'material', label: 'Material', data_type: 'select', options: ['Ceramic', 'Porcelain'], is_required: true, is_active: true, sort_order: 1, unit: null, min_value: null, max_value: null, help_text: null },
  { id: 'a-flush', category_id: 'cat-sanitary', subcategory_id: 'sub-toilets', family_id: 'fam-wc', key: 'flush', label: 'Flush Type', data_type: 'text', options: null, is_required: false, is_active: true, sort_order: 2, unit: null, min_value: null, max_value: null, help_text: null },
  { id: 'a-seat-mat', category_id: 'cat-sanitary', subcategory_id: 'sub-toilets', family_id: 'fam-seats', key: 'material', label: 'Material', data_type: 'select', options: ['Ceramic', 'UF Thermoplastic'], is_required: false, is_active: true, sort_order: 1, unit: null, min_value: null, max_value: null, help_text: null },
];

vi.mock('@/integrations/supabase/client', () => {
  const mkQuery = (rows: any[]) => {
    const chain: any = {
      select: () => chain,
      eq: () => chain,
      in: () => chain,
      order: () => chain,
      limit: () => chain,
      range: async () => ({ data: rows, error: null }),
      then: (resolve: any) => Promise.resolve({ data: rows, error: null }).then(resolve),
    };
    return chain;
  };
  return {
    supabase: {
      from: (table: string) => {
        if (table === 'categories') return mkQuery(CATEGORIES);
        if (table === 'subcategories') return mkQuery(SUBCATEGORIES);
        if (table === 'catalogue_families') return mkQuery(FAMILIES);
        if (table === 'attribute_definitions') return mkQuery(ATTRS);
        if (table === 'currencies') return mkQuery([{ code: 'NGN', name: 'Nigerian Naira' }]);
        if (table === 'listing_media') {
          return {
            select: () => ({
              eq: () => ({
                eq: () => ({
                  limit: async () => ({ data: [{ id: 'lm-1', role: 'primary' }], error: null }),
                }),
                order: async () => ({
                  data: [{ id: 'lm-1', role: 'primary', position: 0, media_id: 'media-1', media_assets: { storage_path: 'seller-1/cloudinary/p1', resource_type: 'image', mime_type: 'image/jpeg' } }],
                  error: null,
                }),
              }),
            }),
          };
        }
        if (table === 'listing_attribute_values') return mkQuery([]);
        if (table === 'listings') {
          return {
            update: (patch: any) => ({
              eq: () => ({
                select: () => ({
                  single: async () => {
                    wizMocks.publishUpdate(patch);
                    return { data: { id: 'listing-1', slug: 'smart-bidet-toilet', status: 'published' }, error: null };
                  },
                }),
              }),
            }),
          };
        }
        return mkQuery([]);
      },
      rpc: (...args: any[]) => wizMocks.rpc(...args),
    },
  };
});

const SELLER: any = {
  id: 'seller-1',
  mode: 'product',
  niche_id: 'niche-1',
  country_code: 'NG',
  region_id: 'reg-1',
  store: {
    display_name: 'ONIKS365',
    slug: 'oniks365',
    country_code: 'NG',
    region_id: 'reg-1',
    city_id: 'city-1',
  },
};

beforeEach(() => {
  vi.clearAllMocks();
  setPendingProductMediaFiles([]);
  if (typeof URL.createObjectURL !== 'function') {
    URL.createObjectURL = vi.fn(() => 'blob:mock-preview');
  }
  wizMocks.rpc.mockResolvedValue({
    data: { id: 'listing-1', slug: 'smart-bidet-toilet', status: 'draft', title: 'Smart Bidet Toilet' },
    error: null,
  });
});

afterEach(() => {
  cleanup();
  setPendingProductMediaFiles([]);
});

function renderWizard() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={qc}>
      <ListingWizard seller={SELLER} listing={null} onSaved={vi.fn()} onBack={vi.fn()} />
    </QueryClientProvider>,
  );
}

describe('6-page ListingWizard product upload UX', () => {
  it('renders the 6-page flow without horizontal step pills, preserves state, hides rotation in cropper, and publishes in one click', async () => {
    const preselected = new File([new Uint8Array(64)], 'toilet.jpg', { type: 'image/jpeg', lastModified: 1 });
    setPendingProductMediaFiles([preselected]);

    renderWizard();

    // Minimal header shows "Media" and NO horizontal step-navigation pills list
    expect(PRODUCT_CREATION_STEPS).toEqual(['Media', 'Category', 'Subcategory', 'Specifications', 'Details', 'Review']);
    expect(screen.getByRole('heading', { name: 'Media' })).toBeInTheDocument();
    expect(screen.queryByRole('list', { name: 'Product creation steps' })).toBeNull();
    expect(screen.getByText('1 item selected')).toBeInTheDocument();

    // Crop opens ImageEditor WITHOUT rotate/flip controls
    fireEvent.click(screen.getByRole('button', { name: 'Crop and reposition photo' }));
    const editor = await screen.findByTestId('mock-image-editor');
    expect(editor).toHaveAttribute('data-allow-transforms', 'false');
    expect(screen.queryByRole('button', { name: 'Rotate 90°' })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(screen.queryByTestId('mock-image-editor')).toBeNull());

    // Page 1 -> Page 2 (Category)
    fireEvent.click(screen.getByRole('button', { name: 'SAVE & NEXT' }));
    await waitFor(() => expect(screen.getByRole('heading', { name: 'Category' })).toBeInTheDocument());
    fireEvent.click(await screen.findByRole('button', { name: /Sanitary Ware/i }));

    // Page 2 -> Page 3 (Subcategory)
    fireEvent.click(screen.getByRole('button', { name: 'NEXT' }));
    await waitFor(() => expect(screen.getByRole('heading', { name: 'Subcategory' })).toBeInTheDocument());
    fireEvent.click(screen.getByRole('button', { name: /Toilets & Smart Closets/i }));

    // Page 3 -> Page 4 (Specifications: combined Family + Specs)
    fireEvent.click(screen.getByRole('button', { name: 'NEXT' }));
    await waitFor(() => expect(screen.getByRole('heading', { name: 'Specifications' })).toBeInTheDocument());

    const familySelect = screen.getByLabelText(/Product Family/i);
    fireEvent.change(familySelect, { target: { value: 'fam-wc' } });
    fireEvent.change(await screen.findByLabelText(/Material/i), { target: { value: 'Ceramic' } });
    fireEvent.change(screen.getByLabelText('Flush Type'), { target: { value: 'Siphonic Dual Flush' } });

    // Changing family safely carries compatible Material & preserves previous family stash when switching back
    fireEvent.change(familySelect, { target: { value: 'fam-seats' } });
    expect((screen.getByLabelText(/Material/i) as HTMLSelectElement).value).toBe('Ceramic');
    fireEvent.change(familySelect, { target: { value: 'fam-wc' } });
    expect((screen.getByLabelText('Flush Type') as HTMLInputElement).value).toBe('Siphonic Dual Flush');

    // Page 4 -> Page 5 (Details: Name, Description, Price, Location)
    fireEvent.click(screen.getByRole('button', { name: 'SAVE & NEXT' }));
    await waitFor(() => expect(screen.getByRole('heading', { name: 'Details' })).toBeInTheDocument());
    fireEvent.change(screen.getByLabelText(/Product name/i), { target: { value: 'Smart Bidet Toilet' } });
    fireEvent.change(screen.getByLabelText('Description'), { target: { value: 'Rimless glazed ceramic water closet.' } });
    fireEvent.change(screen.getByLabelText(/^Price/i), { target: { value: '450000' } });

    // Page 5 -> Page 6 (Review)
    fireEvent.click(screen.getByRole('button', { name: 'SAVE & NEXT' }));
    await waitFor(() => expect(screen.getByRole('heading', { name: 'Review' })).toBeInTheDocument());
    expect(screen.getByText('Smart Bidet Toilet')).toBeInTheDocument();

    // Exactly ONE Publish Product button
    const publishButtons = screen.getAllByRole('button', { name: 'PUBLISH PRODUCT' });
    expect(publishButtons).toHaveLength(1);

    // Back preserves Details & Specifications
    fireEvent.click(screen.getByRole('button', { name: 'Back to Details' }));
    await waitFor(() => expect(screen.getByRole('heading', { name: 'Details' })).toBeInTheDocument());
    expect((screen.getByLabelText(/Product name/i) as HTMLInputElement).value).toBe('Smart Bidet Toilet');
    fireEvent.click(screen.getByRole('button', { name: 'SAVE & NEXT' }));
    await waitFor(() => expect(screen.getByRole('heading', { name: 'Review' })).toBeInTheDocument());

    // One-click PUBLISH PRODUCT submits once and redirects to /s/oniks365
    fireEvent.click(screen.getByRole('button', { name: 'PUBLISH PRODUCT' }));
    await waitFor(() =>
      expect(wizMocks.navigate).toHaveBeenCalledWith({
        to: '/s/$slug',
        params: { slug: 'oniks365' },
        replace: true,
      }),
    );
    expect(wizMocks.publishUpdate).toHaveBeenCalledTimes(1);
    expect(wizMocks.publishUpdate).toHaveBeenCalledWith({ status: 'published' });
  });
});
