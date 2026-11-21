import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';

export type CsDirectory = 'service_provider' | 'product_merchant' | 'customer';
export type CsChannel = 'whatsapp_chat' | 'whatsapp_call' | 'phone_call' | 'email' | 'other';
export type CsOutcome = 'attempted' | 'reached' | 'no_answer' | 'follow_up' | 'resolved' | 'declined' | 'wrong_number';

export const CS_DIRECTORIES: { id: CsDirectory; label: string }[] = [
  { id: 'service_provider', label: 'Service Providers' },
  { id: 'product_merchant', label: 'Product Merchants' },
  { id: 'customer', label: 'Customers' },
];

export const CS_OUTCOMES: { id: CsOutcome; label: string }[] = [
  { id: 'reached', label: 'Reached' },
  { id: 'no_answer', label: 'No answer' },
  { id: 'follow_up', label: 'Follow up' },
  { id: 'resolved', label: 'Resolved' },
  { id: 'declined', label: 'Declined' },
  { id: 'wrong_number', label: 'Wrong number' },
];

export interface CsDirectoryRow {
  user_id: string;
  directory: CsDirectory;
  display_name: string | null;
  email: string | null;
  phone: string | null;
  store_name: string | null;
  store_slug: string | null;
  seller_status: string | null;
  is_verified: boolean | null;
  country_code: string | null;
  region_name: string | null;
  city_name: string | null;
  has_bio: boolean;
  has_avatar: boolean;
  has_cover: boolean;
  has_location: boolean;
  published_count: number;
  draft_count: number;
  rejected_count: number;
  joined_at: string;
  last_contact_at: string | null;
  last_outcome: CsOutcome | null;
  last_channel: CsChannel | null;
  total_count: number;
}

/** Mirror of the database scope rule (public._cs_in_scope) for display and tests. */
export interface CsScope { country_codes: string[]; region_ids: string[]; city_ids: string[] }
export function accountInScope(scope: CsScope, country: string | null, regionId: string | null, cityId: string | null): boolean {
  if (!country || !scope.country_codes.includes(country)) return false;
  if (scope.region_ids.length === 0 && scope.city_ids.length === 0) return true;
  return (!!regionId && scope.region_ids.includes(regionId)) || (!!cityId && scope.city_ids.includes(cityId));
}

/** Digits-only international number for wa.me, or null when unusable. */
export function normalizePhone(raw: string | null | undefined): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  let digits = trimmed.replace(/\D/g, '');
  if (trimmed.startsWith('00')) digits = digits.slice(2);
  if (digits.length < 8 || digits.length > 15) return null;
  if (!trimmed.startsWith('+') && !trimmed.startsWith('00') && digits.startsWith('0')) return null; // local format, country unknown
  return digits;
}

export function whatsappChatUrl(phone: string | null | undefined, text: string): string | null {
  const n = normalizePhone(phone);
  return n ? `https://wa.me/${n}?text=${encodeURIComponent(text)}` : null;
}

export function telUrl(phone: string | null | undefined): string | null {
  const n = normalizePhone(phone);
  return n ? `tel:+${n}` : null;
}

export interface CsTemplate { key: string; label: string; body: (name: string) => string }
export const CS_TEMPLATES: CsTemplate[] = [
  { key: 'welcome', label: 'Welcome / onboarding', body: (n) => `Hello ${n}, welcome to Zitro Market! I'm from Customer Service. Is there anything I can help you set up today?` },
  { key: 'missing_profile', label: 'Missing profile details', body: (n) => `Hello ${n}, your Zitro Market profile is missing a few details (photo, bio or location). Completing it helps buyers trust and find you. Can I help?` },
  { key: 'listing_policy', label: 'Listing correction / policy', body: (n) => `Hello ${n}, one of your Zitro Market listings needs a correction to meet our marketplace policies. May I share what to update?` },
  { key: 'follow_up', label: 'Thank you / follow-up', body: (n) => `Hello ${n}, thank you for your time. I'm following up to check that everything is working well for you on Zitro Market.` },
];

export interface CsCheck { label: string; ok: boolean }
export function inspectionChecklist(r: CsDirectoryRow): CsCheck[] {
  const contact = !!normalizePhone(r.phone);
  if (r.directory === 'customer') {
    return [
      { label: 'Name set', ok: !!r.display_name },
      { label: 'Usable phone', ok: contact },
      { label: 'Location set', ok: r.has_location },
    ];
  }
  return [
    { label: 'Showroom bio', ok: r.has_bio },
    { label: 'Profile photo', ok: r.has_avatar },
    { label: 'Cover photo', ok: r.has_cover },
    { label: 'City set', ok: r.has_location },
    { label: 'Usable WhatsApp', ok: contact },
    { label: 'Account active', ok: r.seller_status === 'active' },
    { label: 'Has published listing', ok: r.published_count > 0 },
    { label: 'No rejected listings', ok: r.rejected_count === 0 },
  ];
}

export function completeness(checks: CsCheck[]): number {
  return checks.length ? Math.round((checks.filter((c) => c.ok).length / checks.length) * 100) : 0;
}

export function regionLabel(r: Pick<CsDirectoryRow, 'city_name' | 'region_name' | 'country_code'>): string {
  return [r.city_name, r.region_name, r.country_code].filter(Boolean).join(', ') || 'Location not set';
}

const rpc = (fn: string, args?: Record<string, unknown>) => (supabase as any).rpc(fn, args);

export function useMyCustomerServiceAccess(enabled = true) {
  return useQuery({
    queryKey: ['customer-service-access'],
    enabled,
    staleTime: 60_000,
    retry: false,
    queryFn: async () => {
      const { data, error } = await rpc('my_customer_service_assignment');
      if (error) throw error;
      const row = (data as any[])?.[0];
      return {
        is_agent: !!row?.is_agent,
        country_codes: (row?.country_codes ?? []) as string[],
        region_names: (row?.region_names ?? []) as string[],
        city_names: (row?.city_names ?? []) as string[],
      };
    },
  });
}

export async function fetchDirectory(directory: CsDirectory, q: string, limit: number, offset: number): Promise<CsDirectoryRow[]> {
  const { data, error } = await rpc('customer_service_directory', { p_directory: directory, p_q: q || null, p_limit: limit, p_offset: offset });
  if (error) throw error;
  return (data ?? []) as CsDirectoryRow[];
}

export async function logContact(args: { target: string; channel: CsChannel; outcome: CsOutcome; template?: string | null; note?: string | null }) {
  const { error } = await rpc('customer_service_log_contact', {
    p_target: args.target, p_channel: args.channel, p_outcome: args.outcome,
    p_template: args.template ?? null, p_note: args.note ?? null,
  });
  if (error) throw error;
}

export async function fetchContactHistory(target: string) {
  const { data, error } = await rpc('customer_service_contact_history', { p_target: target, p_limit: 10 });
  if (error) throw error;
  return (data ?? []) as { id: string; agent_name: string | null; channel: CsChannel; template_key: string | null; outcome: CsOutcome; note: string | null; created_at: string }[];
}

export { rpc as csRpc };
