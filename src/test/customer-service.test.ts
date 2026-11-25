import { describe, expect, it } from 'vitest';
import { accountInScope, normalizePhone, whatsappChatUrl, telUrl, inspectionChecklist, completeness, type CsDirectoryRow } from '@/lib/customer-service';

const ng = { country_codes: ['NG'], region_ids: [], city_ids: [] };
const lagos = { country_codes: ['NG'], region_ids: ['r-lagos'], city_ids: [] };
const abujaCity = { country_codes: ['NG'], region_ids: [], city_ids: ['c-abuja'] };
const lagosSelectedCities = { country_codes: ['NG'], region_ids: ['r-lagos'], city_ids: ['c-ikeja'] };

describe('customer service scope', () => {
  it('country-wide assignment covers every region in that country', () => {
    expect(accountInScope(ng, 'NG', 'r-kano', 'c-kano')).toBe(true);
    expect(accountInScope(ng, 'NG', null, null)).toBe(true);
  });
  it('denies other countries and accounts without a location', () => {
    expect(accountInScope(ng, 'GH', 'r-x', null)).toBe(false);
    expect(accountInScope(ng, null, null, null)).toBe(false);
  });
  it('region assignment only covers that region', () => {
    expect(accountInScope(lagos, 'NG', 'r-lagos', 'c-ikeja')).toBe(true);
    expect(accountInScope(lagos, 'NG', 'r-kano', 'c-kano')).toBe(false);
    expect(accountInScope(lagos, 'NG', null, null)).toBe(false);
  });
  it('city assignment only covers that city', () => {
    expect(accountInScope(abujaCity, 'NG', 'r-fct', 'c-abuja')).toBe(true);
    expect(accountInScope(abujaCity, 'NG', 'r-fct', 'c-gwagwalada')).toBe(false);
  });
  it('selected cities narrow selected regions instead of expanding coverage by union', () => {
    expect(accountInScope(lagosSelectedCities, 'NG', 'r-lagos', 'c-ikeja')).toBe(true);
    expect(accountInScope(lagosSelectedCities, 'NG', 'r-lagos', 'c-lekki')).toBe(false);
    expect(accountInScope(lagosSelectedCities, 'NG', 'r-ogun', 'c-ikeja')).toBe(false);
  });
});

describe('contact links', () => {
  it('normalizes international numbers and rejects local-only ones', () => {
    expect(normalizePhone('+234 803 123 4567')).toBe('2348031234567');
    expect(normalizePhone('008613800138000')).toBe('8613800138000');
    expect(normalizePhone('08031234567')).toBeNull();
    expect(normalizePhone('')).toBeNull();
  });
  it('url-encodes the prefilled WhatsApp message', () => {
    expect(whatsappChatUrl('+2348031234567', 'Hi Ada & co?')).toBe('https://wa.me/2348031234567?text=Hi%20Ada%20%26%20co%3F');
    expect(telUrl('+2348031234567')).toBe('tel:+2348031234567');
    expect(whatsappChatUrl(null, 'x')).toBeNull();
  });
});

describe('inspection checklist', () => {
  const base: CsDirectoryRow = {
    user_id: 'u',
    directory: 'product_merchant',
    display_name: 'Ada',
    email: null,
    phone: '+2348031234567',
    store_name: 'Ada Tiles',
    store_slug: 'ada-tiles',
    seller_status: 'active',
    is_verified: false,
    country_code: 'NG',
    region_name: 'Lagos',
    city_name: 'Ikeja',
    has_bio: true,
    has_avatar: true,
    has_cover: false,
    has_location: true,
    published_count: 2,
    qualifying_count: 2,
    has_three_products: false,
    draft_count: 0,
    rejected_count: 1,
    joined_at: '2026-01-01',
    last_contact_at: null,
    last_outcome: null,
    last_channel: null,
    cs_status: 'new_registration',
    next_follow_up_at: null,
    do_not_contact: false,
    marketer_id: null,
    marketer_name: null,
    acquisition_code: null,
    active_plan_id: null,
    active_plan_name: null,
    niche_name: null,
    display_plan_name: null,
    is_paid_active: false,
    last_inspection_outcome: null,
    last_inspection_at: null,
    open_escalations_count: 0,
    total_count: 1,
  };

  it('calculates seller completeness from 8 standard inspection criteria', () => {
    // 5 of 8 checks pass (cover=false, qualifying_count=2 < 3, rejected_count=1 > 0)
    expect(completeness(inspectionChecklist(base))).toBe(63);
  });

  it('enforces the strict three-product rule for product merchants', () => {
    // With 2 products, three-product check fails
    const checklist2 = inspectionChecklist({ ...base, qualifying_count: 2, has_three_products: false });
    const productCheck2 = checklist2.find((c) => c.label.includes('qualifying product listings'));
    expect(productCheck2).toBeDefined();
    expect(productCheck2?.ok).toBe(false);

    // With 3 genuine products, three-product check passes
    const checklist3 = inspectionChecklist({ ...base, qualifying_count: 3, has_three_products: true });
    const productCheck3 = checklist3.find((c) => c.label.includes('qualifying product listings'));
    expect(productCheck3?.ok).toBe(true);

    // Complete profile with 3 products and no rejections achieves 100%
    const perfectShowroom = {
      ...base,
      has_cover: true,
      qualifying_count: 3,
      has_three_products: true,
      rejected_count: 0,
    };
    expect(completeness(inspectionChecklist(perfectShowroom))).toBe(100);
  });

  it('evaluates service providers based on active service listing requirement', () => {
    const serviceBase = { ...base, directory: 'service_provider' as const, published_count: 0 };
    const list0 = inspectionChecklist(serviceBase);
    const serviceCheck0 = list0.find((c) => c.label.includes('active service listing'));
    expect(serviceCheck0?.ok).toBe(false);

    const serviceWithListing = { ...serviceBase, published_count: 1 };
    const list1 = inspectionChecklist(serviceWithListing);
    const serviceCheck1 = list1.find((c) => c.label.includes('active service listing'));
    expect(serviceCheck1?.ok).toBe(true);
  });

  it('evaluates customers using customer checks', () => {
    const customerChecks = inspectionChecklist({ ...base, directory: 'customer' });
    expect(customerChecks.map((c) => c.label)).toEqual([
      'Name recorded',
      'Usable contact phone',
      'Location verified',
    ]);
    expect(completeness(customerChecks)).toBe(100);
  });
});

describe('workflow statuses and metadata', () => {
  it('covers all 17 workflow statuses in CS_STATUS_META', async () => {
    const { CS_STATUS_META } = await import('@/lib/customer-service');
    const expectedStatuses = [
      'new_registration',
      'awaiting_review',
      'review_in_progress',
      'incomplete_showroom',
      'ready_for_contact',
      'contacted',
      'awaiting_customer_response',
      'completion_in_progress',
      'free_showroom_complete',
      'subscription_interested',
      'awaiting_payment',
      'paid_and_active',
      'follow_up_scheduled',
      'support_escalation',
      'unreachable',
      'not_interested',
      'do_not_contact',
    ];

    expect(Object.keys(CS_STATUS_META).length).toBe(17);
    for (const status of expectedStatuses) {
      expect(CS_STATUS_META[status as keyof typeof CS_STATUS_META]).toBeDefined();
      expect(CS_STATUS_META[status as keyof typeof CS_STATUS_META].label).toBeTruthy();
      expect(CS_STATUS_META[status as keyof typeof CS_STATUS_META].variant).toBeTruthy();
    }
  });

  it('provides all 13 escalation categories and 10 feedback categories', async () => {
    const { CS_ESCALATION_CATEGORIES, CS_FEEDBACK_CATEGORIES } = await import('@/lib/customer-service');
    expect(CS_ESCALATION_CATEGORIES.length).toBe(13);
    expect(CS_FEEDBACK_CATEGORIES.length).toBe(10);
  });

  it('exposes /admin/customer-service directly in Command Center navigation', async () => {
    const { ADMIN_NAV, ADMIN_NAV_SECTIONS } = await import('@/lib/admin');
    expect(ADMIN_NAV.some((item) => item.to === '/admin/customer-service')).toBe(true);
    expect(
      ADMIN_NAV_SECTIONS.some((sec) =>
        sec.items.some((item) => item.to === '/admin/customer-service' && item.label === 'Customer Service')
      )
    ).toBe(true);
  });
});
