import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';

/** UI hint only — every admin read/write is enforced by RLS and ADMIN_REQUIRED checks in the database. */
export function useIsAdmin(userId: string | undefined) {
  return useQuery({
    queryKey: ['is-admin', userId],
    enabled: !!userId,
    queryFn: async () => {
      try {
        const { data, error } = await supabase.rpc('is_admin');
        return !error && data === true;
      } catch {
        return false;
      }
    },
    staleTime: 60_000,
  });
}

export const ADMIN_NAV_SECTIONS = [
  {
    section: 'Overview',
    items: [{ to: '/admin', label: 'Command Center Overview' }],
  },
  {
    section: 'Marketplace Analytics',
    items: [
      { to: '/admin/analytics', label: 'Analytics & Engagement' },
      { to: '/admin/product-listings', label: 'Product Listings' },
      { to: '/admin/service-listings', label: 'Service Listings' },
      { to: '/admin/product-architecture', label: 'Product Architecture' },
      { to: '/admin/service-architecture', label: 'Service Architecture' },
    ],
  },
  {
    section: 'Search & SEO Intelligence',
    items: [{ to: '/admin/seo', label: 'Search & SEO Intelligence' },
      { to: '/admin/push', label: 'Push Campaigns' }],
  },
  {
    section: 'User & Seller Management',
    items: [
      { to: '/admin/users', label: 'Users & Sellers' },
      { to: '/admin/customer-service', label: 'Customer Service' },
    ],
  },
  {
    section: 'Subscriptions & Revenue Operations',
    items: [
      { to: '/admin/payments', label: 'Payment Submissions' },
      { to: '/admin/plans', label: 'Subscription Plans' },
      { to: '/admin/bank-accounts', label: 'Receiving Accounts' },
      { to: '/admin/coins', label: 'Coins & Wallet Economics' },
      { to: '/admin/referrals', label: 'Referrals & Onboarding' },
      { to: '/admin/marketers', label: 'Marketers & Acquisitions' },
      { to: '/admin/moderation', label: 'Social & Gift Safety' },
    ],
  },
  {
    section: 'Verification & Trust',
    items: [{ to: '/admin/verification', label: 'Verification Queue' }],
  },
  {
    section: 'Customer Support',
    items: [{ to: '/admin/support', label: 'Support & Knowledge Base' }],
  },
  {
    section: 'Platform Operations',
    items: [
      { to: '/admin/audit', label: 'Activity & Audit Log' },
      { to: '/admin/settings', label: 'System Settings' },
    ],
  },
] as const;

export const ADMIN_NAV = [
  { to: '/admin', label: 'Command Center Overview' },
  { to: '/admin/analytics', label: 'Analytics & Engagement' },
  { to: '/admin/product-listings', label: 'Product Listings' },
  { to: '/admin/service-listings', label: 'Service Listings' },
  { to: '/admin/product-architecture', label: 'Product Architecture' },
  { to: '/admin/service-architecture', label: 'Service Architecture' },
  { to: '/admin/seo', label: 'Search & SEO Intelligence' },
  { to: '/admin/push', label: 'Push Campaigns' },
  { to: '/admin/users', label: 'Users & Sellers' },
  { to: '/admin/customer-service', label: 'Customer Service' },
  { to: '/admin/payments', label: 'Payment Submissions' },
  { to: '/admin/plans', label: 'Subscription Plans' },
  { to: '/admin/bank-accounts', label: 'Receiving Accounts' },
  { to: '/admin/coins', label: 'Coins & Wallet Economics' },
  { to: '/admin/referrals', label: 'Referrals & Onboarding' },
  { to: '/admin/marketers', label: 'Marketers & Acquisitions' },
  { to: '/admin/moderation', label: 'Social & Gift Safety' },
  { to: '/admin/verification', label: 'Verification Queue' },
  { to: '/admin/support', label: 'Support & Knowledge Base' },
  { to: '/admin/audit', label: 'Activity & Audit Log' },
  { to: '/admin/settings', label: 'System Settings' },
] as const;

/** Numeric limits a plan can define; the database rejects unknown keys and enforces these in triggers. */
export const ENTITLEMENT_KEYS = [
  { key: 'max_active_listings', label: 'Maximum active products', enforced: true },
  { key: 'max_categories', label: 'Maximum product categories', enforced: true },
  { key: 'max_images_per_listing', label: 'Images per product', enforced: true },
  { key: 'max_videos_per_listing', label: 'Videos per product', enforced: true },
  { key: 'max_active_services', label: 'Maximum active services', enforced: true },
  { key: 'max_service_categories', label: 'Maximum service categories', enforced: true },
  { key: 'max_service_images', label: 'Images per service portfolio', enforced: true },
  { key: 'max_service_videos', label: 'Videos per service portfolio', enforced: true },
  { key: 'auto_refresh_interval_hours', label: 'Auto-refresh interval (hours)', enforced: true },
  { key: 'max_families', label: 'Seller product families', enforced: false },
  { key: 'featured_slots', label: 'Featured discovery slots', enforced: false },
] as const;

export const PRODUCT_ENTITLEMENT_KEYS = [
  { key: 'max_active_listings', label: 'Maximum active products', enforced: true },
  { key: 'max_categories', label: 'Maximum product categories', enforced: true },
  { key: 'max_subcategories', label: 'Maximum product subcategories', enforced: true },
  { key: 'max_images_per_listing', label: 'Images per product', enforced: true },
  { key: 'max_videos_per_listing', label: 'Videos per product', enforced: true },
  { key: 'auto_refresh_interval_hours', label: 'Auto-refresh interval (hours)', enforced: true },
  { key: 'max_families', label: 'Seller product families', enforced: false },
  { key: 'featured_slots', label: 'Featured discovery slots', enforced: false },
] as const;

export const SERVICE_ENTITLEMENT_KEYS = [
  { key: 'max_active_services', label: 'Maximum active services', enforced: true },
  { key: 'max_service_categories', label: 'Maximum service categories', enforced: true },
  { key: 'max_service_subcategories', label: 'Maximum service subcategories', enforced: true },
  { key: 'max_service_images', label: 'Images per service portfolio', enforced: true },
  { key: 'max_service_videos', label: 'Videos per service portfolio', enforced: true },
  { key: 'auto_refresh_interval_hours', label: 'Auto-refresh interval (hours)', enforced: true },
  { key: 'featured_slots', label: 'Featured discovery slots', enforced: false },
] as const;

/** On/off feature permissions stored on the plan; read by future feature gates. */
export const FEATURE_FLAGS = [
  { key: 'showroom_cover', label: 'Showroom cover image' },
  { key: 'priority_search', label: 'Priority in search & discovery' },
  { key: 'verification_badge', label: 'Eligible for verification badge' },
  { key: 'analytics', label: 'Seller analytics' },
] as const;

export const PAGE_SIZE = 20;
export const fmtDate = (d: string | null | undefined) =>
  d ? new Date(d).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' }) : '—';
