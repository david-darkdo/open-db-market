import { describe, expect, it } from 'vitest';
import { evaluateBusinessProfileCompletion } from '@/lib/format';
import { FAQ_CATEGORIES, SUPPORT_TOPIC_CHIPS } from '@/lib/support.functions';
import { ADMIN_NAV_SECTIONS } from '@/lib/admin';

describe('Phase 4C-4D: Business Profile Evaluation, Support Journey & Command Center Structure', () => {
  it('evaluates complete business profile when all 7 fields are present', () => {
    const res = evaluateBusinessProfileCompletion(
      {
        display_name: 'De Enreach Concept',
        bio: 'Industrial machinery and commercial equipment supplier in Lagos.',
        city: 'Ikeja',
        state: 'Lagos',
        avatar_media_id: 'media-1',
        cover_media_id: 'media-2',
      },
      {
        whatsapp_e164: '+2348012345678',
        niche_id: 'niche-1',
      }
    );

    expect(res.status).toBe('complete');
    expect(res.statusLabel).toBe('Profile complete');
    expect(res.completedCount).toBe(7);
    expect(res.totalCount).toBe(7);
  });

  it('evaluates needs_attention when essential fields are complete but cover image is missing', () => {
    const res = evaluateBusinessProfileCompletion(
      {
        display_name: 'De Enreach Concept',
        bio: 'Industrial machinery and commercial equipment supplier in Lagos.',
        city: 'Ikeja',
        state: 'Lagos',
        avatar_media_id: 'media-1',
        cover_media_id: null,
      },
      {
        whatsapp_e164: '+2348012345678',
        niche_id: 'niche-1',
      }
    );

    expect(res.status).toBe('needs_attention');
    expect(res.statusLabel).toBe('Profile needs attention');
    expect(res.completedCount).toBe(6);
  });

  it('evaluates incomplete when essential identity or contact fields are missing', () => {
    const res = evaluateBusinessProfileCompletion(
      {
        display_name: 'De Enreach',
        bio: null,
        city: null,
        state: null,
      },
      {
        whatsapp_e164: '',
        niche_id: '',
      }
    );

    expect(res.status).toBe('incomplete');
    expect(res.statusLabel).toBe('Profile incomplete');
    expect(res.completedCount).toBe(1);
  });

  it('provides the 8 required support conversation topic chips and 6 FAQ categories', () => {
    expect(SUPPORT_TOPIC_CHIPS.map((c) => c.label)).toEqual([
      'Buying & Orders',
      'Selling & Showrooms',
      'Products & Services',
      'Subscriptions & Payments',
      'Verification & Business Profile',
      'Account & Login',
      'Reporting a Problem',
      'Other Enquiries',
    ]);

    expect(FAQ_CATEGORIES.map((c) => c.key)).toEqual([
      'Buying & Orders',
      'Selling & Showrooms',
      'Subscriptions & Payments',
      'Verification & Trust',
      'Account & Security',
      'Platform Policies',
    ]);
  });

  it('organizes Command Center navigation into the 8 operational groups', () => {
    expect(ADMIN_NAV_SECTIONS.map((s) => s.section)).toEqual([
      'Overview',
      'Marketplace Analytics',
      'Search & SEO Intelligence',
      'User & Seller Management',
      'Subscriptions & Revenue Operations',
      'Verification & Trust',
      'Customer Support',
      'Platform Operations',
    ]);
  });
});
