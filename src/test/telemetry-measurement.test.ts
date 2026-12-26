import { describe, expect, it, vi, beforeEach, afterEach } from 'vitest';
import {
  getSessionId,
  getReferrerSource,
  trackPageView,
  trackSearchResultClick,
  trackWhatsAppInquiry,
  trackTelephoneInquiry,
  trackMarketplaceEvent,
} from '@/lib/telemetry';
import * as teleFns from '@/lib/telemetry.functions';

describe('Phase 3C: Marketplace Measurement & Telemetry Suite', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    if (typeof window !== 'undefined') {
      window.sessionStorage.clear();
    }
  });

  describe('1. Anonymous Session Lifecycle', () => {
    it('generates a privacy-conscious, valid session ID between 8 and 128 characters', () => {
      const sessionId = getSessionId();
      expect(typeof sessionId).toBe('string');
      expect(sessionId.length).toBeGreaterThanOrEqual(8);
      expect(sessionId.length).toBeLessThanOrEqual(128);
      expect(sessionId.startsWith('zs_') || sessionId.startsWith('zm_') || sessionId.startsWith('ssr_')).toBe(true);
    });

    it('persists the same session ID across subsequent calls in the same session', () => {
      const id1 = getSessionId();
      const id2 = getSessionId();
      expect(id1).toBe(id2);
    });
  });

  describe('2. Privacy-Safe Referrer Resolution', () => {
    it('accurately resolves internal marketplace discovery sources', () => {
      // Direct visit fallback
      const source = getReferrerSource();
      expect(['direct', 'unknown', 'search', 'category', 'services', 'feed']).toContain(source);
    });
  });

  describe('3. Search Result Selection & Rank Tracking (Workstream A)', () => {
    it('dispatches search_click with entity ID, rank position, and originating searchEventId', () => {
      const spy = vi.spyOn(teleFns, 'recordMarketplaceEventFn').mockResolvedValue({
        ok: true,
        recorded: true,
        id: 'mock-evt-1',
      } as any);

      trackSearchResultClick({
        searchEventId: '00000000-0000-4000-8000-000000000001',
        entityId: '0d8d100d-c89f-4ae7-a2cc-81376b902fff',
        entityType: 'product',
        rankPosition: 3,
        sourceComponent: 'search_products_tab',
      });

      expect(spy).toHaveBeenCalledTimes(1);
      const callData = spy.mock.calls[0][0].data;
      expect(callData.eventType).toBe('search_click');
      expect(callData.entityType).toBe('product');
      expect(callData.entityId).toBe('0d8d100d-c89f-4ae7-a2cc-81376b902fff');
      expect(callData.searchEventId).toBe('00000000-0000-4000-8000-000000000001');
      expect(callData.rankPosition).toBe(3);
      expect(callData.sourceComponent).toBe('search_products_tab');
      expect(callData.referrerSource).toBe('search');
    });

    it('enforces minimum rank position of 1 for result clicks', () => {
      const spy = vi.spyOn(teleFns, 'recordMarketplaceEventFn').mockResolvedValue({
        ok: true,
        recorded: true,
      } as any);

      trackSearchResultClick({
        entityId: 'service-1',
        entityType: 'service',
        rankPosition: 0,
      });

      expect(spy.mock.calls[0][0].data.rankPosition).toBe(1);
    });
  });

  describe('4. View Tracking & Deduplication (Workstream B)', () => {
    it('dispatches view event for product, service, and showroom', () => {
      const spy = vi.spyOn(teleFns, 'recordMarketplaceEventFn').mockResolvedValue({
        ok: true,
        recorded: true,
      } as any);

      trackPageView({
        entityType: 'product',
        entityId: 'prod-unique-1',
        sellerId: 'seller-1',
      });

      expect(spy).toHaveBeenCalledTimes(1);
      const data = spy.mock.calls[0][0].data;
      expect(data.eventType).toBe('view');
      expect(data.entityType).toBe('product');
      expect(data.entityId).toBe('prod-unique-1');
      expect(data.sellerId).toBe('seller-1');
      expect(data.sourceComponent).toBe('product_detail');
    });

    it('deduplicates immediate repeated views for the same entity in the same session', () => {
      const spy = vi.spyOn(teleFns, 'recordMarketplaceEventFn').mockResolvedValue({
        ok: true,
        recorded: true,
      } as any);

      trackPageView({
        entityType: 'service',
        entityId: 'service-unique-2',
        sellerId: 'seller-2',
      });

      // Immediate refresh / second render
      trackPageView({
        entityType: 'service',
        entityId: 'service-unique-2',
        sellerId: 'seller-2',
      });

      // Third call
      trackPageView({
        entityType: 'service',
        entityId: 'service-unique-2',
        sellerId: 'seller-2',
      });

      // Must only dispatch once!
      expect(spy).toHaveBeenCalledTimes(1);
    });
  });

  describe('5. WhatsApp Inquiry Telemetry (Workstream C)', () => {
    it('captures WhatsApp inquiries across product, service, showroom, and cart', () => {
      const spy = vi.spyOn(teleFns, 'recordMarketplaceEventFn').mockResolvedValue({
        ok: true,
        recorded: true,
      } as any);

      // Product context
      trackWhatsAppInquiry({
        entityType: 'product',
        entityId: 'prod-1',
        sellerId: 'seller-1',
        sourceComponent: 'product_detail',
      });

      // Service context
      trackWhatsAppInquiry({
        entityType: 'service',
        entityId: 'serv-1',
        sellerId: 'seller-2',
        sourceComponent: 'service_detail',
      });

      // Showroom context
      trackWhatsAppInquiry({
        entityType: 'showroom',
        entityId: 'store-1',
        sellerId: 'seller-3',
        sourceComponent: 'showroom_profile',
      });

      // Cart checkout context
      trackWhatsAppInquiry({
        entityType: 'cart',
        sellerId: 'seller-4',
        sourceComponent: 'cart_checkout',
        metadata: { itemsCount: 3, totalNgn: 45000 },
      });

      expect(spy).toHaveBeenCalledTimes(4);
      expect(spy.mock.calls[0][0].data.sourceComponent).toBe('product_detail');
      expect(spy.mock.calls[1][0].data.sourceComponent).toBe('service_detail');
      expect(spy.mock.calls[2][0].data.sourceComponent).toBe('showroom_profile');
      expect(spy.mock.calls[3][0].data.sourceComponent).toBe('cart_checkout');
      expect(spy.mock.calls[3][0].data.metadata).toMatchObject({ itemsCount: 3, totalNgn: 45000, event_classification: 'whatsapp_clicked' });
      expect(String((spy.mock.calls[3][0].data.metadata as any)?.inquiry_ref ?? '')).toContain('ZITRO-WA-');
    });

    it('debounces rapid double-clicks on WhatsApp inquiry buttons', () => {
      const spy = vi.spyOn(teleFns, 'recordMarketplaceEventFn').mockResolvedValue({
        ok: true,
        recorded: true,
      } as any);

      // Fast double click
      trackWhatsAppInquiry({
        entityType: 'product',
        entityId: 'prod-debounce-1',
        sourceComponent: 'product_detail',
      });

      trackWhatsAppInquiry({
        entityType: 'product',
        entityId: 'prod-debounce-1',
        sourceComponent: 'product_detail',
      });

      expect(spy).toHaveBeenCalledTimes(1);
    });
  });

  describe('6. Failure Absorption & Non-Blocking Resilience', () => {
    it('absorbs network and server exceptions without throwing or disrupting execution', () => {
      vi.spyOn(teleFns, 'recordMarketplaceEventFn').mockRejectedValue(
        new Error('Network timeout or database unreachable')
      );

      expect(() => {
        trackMarketplaceEvent({
          eventType: 'whatsapp_inquiry',
          entityType: 'product',
          entityId: 'prod-fail-test',
          sourceComponent: 'test_component',
        });
      }).not.toThrow();
    });
  });

  describe('7. Telephone Telemetry (Workstream D)', () => {
    it('dispatches telephone_inquiry when invoked', () => {
      const spy = vi.spyOn(teleFns, 'recordMarketplaceEventFn').mockResolvedValue({
        ok: true,
        recorded: true,
      } as any);

      trackTelephoneInquiry({
        entityType: 'showroom',
        entityId: 'store-phone-1',
        sellerId: 'seller-phone-1',
        sourceComponent: 'showroom_header',
      });

      expect(spy).toHaveBeenCalledTimes(1);
      expect(spy.mock.calls[0][0].data.eventType).toBe('telephone_inquiry');
    });
  });
});
