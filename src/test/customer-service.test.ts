import { describe, expect, it } from 'vitest';
import { accountInScope, normalizePhone, whatsappChatUrl, telUrl, inspectionChecklist, completeness, type CsDirectoryRow } from '@/lib/customer-service';

const ng = { country_codes: ['NG'], region_ids: [], city_ids: [] };
const lagos = { country_codes: ['NG'], region_ids: ['r-lagos'], city_ids: [] };
const abujaCity = { country_codes: ['NG'], region_ids: [], city_ids: ['c-abuja'] };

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
    user_id: 'u', directory: 'product_merchant', display_name: 'Ada', email: null, phone: '+2348031234567',
    store_name: 'Ada Tiles', store_slug: 'ada-tiles', seller_status: 'active', is_verified: false,
    country_code: 'NG', region_name: 'Lagos', city_name: 'Ikeja', has_bio: true, has_avatar: true, has_cover: false,
    has_location: true, published_count: 2, draft_count: 0, rejected_count: 1, joined_at: '', last_contact_at: null,
    last_outcome: null, last_channel: null, total_count: 1,
  };
  it('scores seller completeness from real fields', () => {
    expect(completeness(inspectionChecklist(base))).toBe(75);
  });
  it('customers use the customer checks', () => {
    expect(inspectionChecklist({ ...base, directory: 'customer' }).map((c) => c.label)).toEqual(['Name set', 'Usable phone', 'Location set']);
  });
});
