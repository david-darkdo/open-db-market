import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import {
  ATTENTION_META,
  CS_ESCALATION_CATEGORIES,
  CS_FEEDBACK_CATEGORIES,
  CS_TEMPLATES,
  LIFECYCLE_STAGE_META,
  accountInScope,
  formatAttentionTiming,
  friendlyCsError,
  normalizePhone,
  telUrl,
  whatsappChatUrl,
  type LifecycleStageKey,
} from '@/lib/customer-service';
import { ADMIN_NAV, ADMIN_NAV_SECTIONS } from '@/lib/admin';

describe('Customer Lifecycle & Support Service Layer', () => {
  it('enforces geographic scope cleanly across country, state, city and locality', () => {
    const enuguFctRep = {
      assignment_role: 'operational' as const,
      country_codes: ['NG'],
      region_ids: ['region-enugu', 'region-fct'],
      city_ids: [],
      locality_ids: [],
    };
    expect(accountInScope(enuguFctRep, 'NG', 'region-enugu', null)).toBe(true);
    expect(accountInScope(enuguFctRep, 'NG', 'region-fct', 'city-abuja')).toBe(true);
    expect(accountInScope(enuguFctRep, 'NG', 'region-lagos', 'city-ikeja')).toBe(false);
    expect(accountInScope(enuguFctRep, 'GH', 'region-enugu', null)).toBe(false);
    expect(accountInScope(enuguFctRep, null, 'region-enugu', null)).toBe(false);

    const abujaLocalityRep = {
      assignment_role: 'operational' as const,
      country_codes: ['NG'],
      region_ids: ['region-fct'],
      city_ids: ['city-abuja'],
      locality_ids: ['loc-wuse', 'loc-gwarinpa'],
    };
    expect(accountInScope(abujaLocalityRep, 'NG', 'region-fct', 'city-abuja', 'loc-wuse')).toBe(true);

    const nationalOversight = {
      assignment_role: 'national_oversight' as const,
      country_codes: ['NG'],
      region_ids: [],
      city_ids: [],
      locality_ids: [],
    };
    expect(accountInScope(nationalOversight, 'NG', 'region-kano', 'city-kano')).toBe(true);
    expect(accountInScope(nationalOversight, 'GB', 'region-london', 'city-london')).toBe(false);
  });

  it('normalizes phone numbers into WhatsApp and tel links safely', () => {
    expect(normalizePhone('0803 123 4567')).toBe('2348031234567');
    expect(normalizePhone('+2348031234567')).toBe('2348031234567');
    expect(normalizePhone('123')).toBeNull();

    expect(whatsappChatUrl('08031234567', 'Hello Seller')).toBe(
      'https://wa.me/2348031234567?text=Hello%20Seller',
    );
    expect(telUrl('+2348031234567')).toBe('tel:+2348031234567');
  });

  it('provides all 6 Zitro Coin aligned stage templates in the corrected lifecycle progression order', () => {
    const stages = Object.keys(LIFECYCLE_STAGE_META) as LifecycleStageKey[];
    expect(stages).toEqual([
      'business_setup',
      'product_activation',
      'wallet_promo',
      'catalogue_growth',
      'visibility_promo',
      'growth_retention',
    ]);

    for (const stage of stages) {
      const msg = CS_TEMPLATES[stage].buildMessage(
        {
          display_name: 'Chinedu',
          store_name: 'Abuja Doors',
          sleeping_count: 5,
          active_count: 1,
          outstanding_requirements: ['Cover banner image'],
          wallet_spendable: 120,
        },
        'Lois',
      );
      expect(msg).toContain('Lois');
      expect(msg).not.toContain('13,500');
      expect(msg).not.toContain('201,000');
    }

    const sleepingMsg = CS_TEMPLATES.catalogue_growth.buildMessage(
      {
        display_name: 'Ada',
        store_name: 'Enugu Interiors',
        sleeping_count: 7,
        active_count: 1,
        outstanding_requirements: [],
        wallet_spendable: 0,
      },
      'Lois',
    );
    expect(sleepingMsg).toContain('7 extra uploaded item(s)');
    expect(sleepingMsg).toContain('safely preserved');
  });

  it('formats 7-day attention deadline timing and Do Not Touch accurately', () => {
    const now = Date.parse('2026-12-29T12:00:00Z');
    expect(formatAttentionTiming('opted_out', null, now)).toBe('Opted Out');
    expect(formatAttentionTiming('do_not_touch', null, now)).toBe('Do Not Touch');
    expect(formatAttentionTiming('completed', null, now)).toBe('Protected Account');
    expect(formatAttentionTiming('escalated', null, now)).toBe('Escalation / Ticket Open');
    expect(formatAttentionTiming('overdue', '2026-12-27T12:00:00Z', now)).toBe('2d overdue');
    expect(formatAttentionTiming('due_soon', '2026-12-30T12:00:00Z', now)).toBe('24h left');
    expect(formatAttentionTiming('on_track', '2027-01-03T12:00:00Z', now)).toBe('5d left');
    expect(ATTENTION_META.escalated.priority).toBeLessThan(ATTENTION_META.overdue.priority);
    expect(ATTENTION_META.overdue.priority).toBeLessThan(ATTENTION_META.due_soon.priority);
  });

  it('maps database constraint & guard errors into helpful representative guidance', () => {
    expect(friendlyCsError(new Error('CS_DISPLAY_NAME_REQUIRED'))).toContain('CS Display Name');
    expect(friendlyCsError(new Error('CS_TERRITORY_OVERLAP: conflict'))).toContain('National Oversight');
    expect(friendlyCsError(new Error('CUSTOMER_MARKED_DO_NOT_CONTACT'))).toContain('Internal Observation');
    expect(friendlyCsError(new Error('DO_NOT_TOUCH_RESTRICTED'))).toContain('Founder');
    expect(friendlyCsError(new Error('FOUNDER_OR_OWNER_REQUIRED'))).toContain('Founder / Owner');
    expect(friendlyCsError(new Error('DO_NOT_TOUCH_REASON_REQUIRED'))).toContain('reason');
    expect(friendlyCsError(new Error('IMMUTABLE_CS_RECORD'))).toContain('Add Correction');
  });

  it('retains all database check-constraint feedback & escalation categories', () => {
    expect(CS_FEEDBACK_CATEGORIES.length).toBeGreaterThanOrEqual(10);
    expect(CS_ESCALATION_CATEGORIES.length).toBeGreaterThanOrEqual(13);
  });

  it('keeps /admin/customer-service directly accessible in Command Center navigation', () => {
    expect(ADMIN_NAV.some((item) => item.to === '/admin/customer-service')).toBe(true);
    expect(
      ADMIN_NAV_SECTIONS.some((sec) =>
        sec.items.some((item) => item.to === '/admin/customer-service' && item.label === 'Customer Service'),
      ),
    ).toBe(true);
  });

  it('keeps Supabase and Drizzle CS lifecycle migrations identical with core invariants', () => {
    const supaSql = readFileSync(
      'supabase/migrations/20261229190000_cs_lifecycle_architecture_foundation.sql',
      'utf8',
    );
    const drizzleSql = readFileSync(
      'drizzle/migrations/0136_cs_lifecycle_architecture_foundation.sql',
      'utf8',
    );
    expect(drizzleSql).toBe(supaSql);
    expect(supaSql).toContain('public.cs_evaluate_business_lifecycle');
    expect(supaSql).toContain('public._cs_territories_overlap');
    expect(supaSql).toContain('public.run_customer_service_attention_worker');
    expect(supaSql).toContain('public.admin_save_customer_service_representative_v2');
    expect(supaSql).toContain('IMMUTABLE_CS_RECORD');
    expect(supaSql).toContain('zitro-cs-attention-worker');

    const supaCorrSql = readFileSync(
      'supabase/migrations/20261230070000_cs_lifecycle_progression_and_do_not_touch.sql',
      'utf8',
    );
    const drizzleCorrSql = readFileSync(
      'drizzle/migrations/0137_cs_lifecycle_progression_and_do_not_touch.sql',
      'utf8',
    );
    expect(drizzleCorrSql).toBe(supaCorrSql);
    expect(supaCorrSql).toContain('cs_contact_authorisations');
    expect(supaCorrSql).toContain('cs_protection_audit_logs');
    expect(supaCorrSql).toContain('_cs_consume_outreach_permission');
    expect(supaCorrSql).toContain('FOUNDER_OR_OWNER_REQUIRED');
    expect(supaCorrSql).toContain('DO_NOT_TOUCH_RESTRICTED');
  });

  it('renders clean stage pills directly without clutter banner above stages on /customer-service', () => {
    const routeSrc = readFileSync('src/routes/_authenticated/customer-service.tsx', 'utf8');
    expect(routeSrc).toContain('Customer Lifecycle Stages');
    expect(routeSrc).toContain('Settings & Guide');
    expect(routeSrc).not.toContain('SubscriptionEducationModal');
  });

  it('provides all-accounts dropdown and search filter in Section 1 and restricted-only account list in Section 2 of Do Not Touch', () => {
    const dntSrc = readFileSync('src/components/admin/AdminCsDoNotTouchPanel.tsx', 'utf8');
    const libSrc = readFileSync('src/lib/customer-service.ts', 'utf8');
    expect(libSrc).toContain('fetchAllAdminAccountsForCs');
    expect(dntSrc).toContain('fetchAllAdminAccountsForCs');
    expect(dntSrc).toContain('Select platform account to mark Do Not Touch');
    expect(dntSrc).toContain('Select restricted account for contact authorisation');
    expect(dntSrc).toContain('restrictedUserIds');
  });
});
