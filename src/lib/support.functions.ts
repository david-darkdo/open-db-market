import { createServerFn } from '@tanstack/react-start';
import { publicDb } from './public-db.server';

export interface SupportFaqRow {
  id: string;
  category: string;
  question: string;
  answer: string;
  sort_order: number;
  is_published: boolean;
  created_at: string;
  updated_at: string;
}

export interface SupportGuideRow {
  id: string;
  slug: string;
  category: string;
  heading: string;
  short_description: string;
  body_content: string;
  media_url: string | null;
  sort_order: number;
  is_published: boolean;
  created_at: string;
  updated_at: string;
}

export interface SupportPublicContent {
  faqs: SupportFaqRow[];
  guides: SupportGuideRow[];
  supportWhatsappE164: string | null;
}

export const FAQ_CATEGORIES: Array<{ key: string; label: string; description: string }> = [
  {
    key: 'Buying & Orders',
    label: 'Buying & Orders',
    description: 'Finding products and services, confirming availability, and contacting sellers on WhatsApp.',
  },
  {
    key: 'Selling & Showrooms',
    label: 'Selling & Showrooms',
    description: 'Creating a showroom, publishing products or services, and tracking showroom visitors and clicks.',
  },
  {
    key: 'Subscriptions & Payments',
    label: 'Subscriptions & Payments',
    description: 'Plan tiers, publication entitlements, bank transfer receipts, renewals, and expiration.',
  },
  {
    key: 'Verification & Trust',
    label: 'Verification & Trust',
    description: 'How business verification works and what the Verified Business badge means for buyers.',
  },
  {
    key: 'Account & Security',
    label: 'Account & Security',
    description: 'Creating an account, signing in, updating business details, and account recovery.',
  },
  {
    key: 'Platform Policies',
    label: 'Platform Policies',
    description: 'Marketplace rules, prohibited items, privacy protection, and reporting violations.',
  },
];

export const GUIDE_CATEGORIES: Array<{ key: string; label: string }> = [
  { key: 'Getting Started', label: 'Getting Started' },
  { key: 'Buying Guide', label: 'Buying Guide' },
  { key: 'Selling Guide', label: 'Selling Guide' },
  { key: 'Subscriptions', label: 'Subscriptions' },
  { key: 'Trust & Policies', label: 'Trust & Policies' },
];

export const SUPPORT_TOPIC_CHIPS: Array<{
  label: string;
  category: 'buying' | 'selling' | 'general' | 'subscriptions' | 'verification' | 'account' | 'report' | 'other';
  promptText: string;
}> = [
  {
    label: 'Buying & Orders',
    category: 'buying',
    promptText: 'I need help with buying or inquiring about an order on Zitro Market.',
  },
  {
    label: 'Selling & Showrooms',
    category: 'selling',
    promptText: 'I need help with my seller showroom or managing my business on Zitro Market.',
  },
  {
    label: 'Products & Services',
    category: 'general',
    promptText: 'I have a question about listing or browsing products and services.',
  },
  {
    label: 'Subscriptions & Payments',
    category: 'subscriptions',
    promptText: 'I need assistance with a seller subscription plan or payment receipt verification.',
  },
  {
    label: 'Verification & Business Profile',
    category: 'verification',
    promptText: 'I need help with Business Verification or completing my Business Profile.',
  },
  {
    label: 'Account & Login',
    category: 'account',
    promptText: 'I need help accessing or managing my Zitro Market account.',
  },
  {
    label: 'Reporting a Problem',
    category: 'report',
    promptText: 'I would like to report a problem with a listing, seller, or technical feature.',
  },
  {
    label: 'Other Enquiries',
    category: 'other',
    promptText: 'I have a general enquiry for Zitro Market Support.',
  },
];

export const getSupportPublicContentFn = createServerFn({ method: 'GET' }).handler(
  async (): Promise<SupportPublicContent> => {
    try {
      const sb = publicDb() as any;
      const [faqsRes, guidesRes, waSettingRes] = await Promise.all([
        sb
          .from('support_faqs')
          .select('id,category,question,answer,sort_order,is_published,created_at,updated_at')
          .eq('is_published', true)
          .order('sort_order', { ascending: true })
          .order('created_at', { ascending: true }),
        sb
          .from('support_guides')
          .select('id,slug,category,heading,short_description,body_content,media_url,sort_order,is_published,created_at,updated_at')
          .eq('is_published', true)
          .order('sort_order', { ascending: true })
          .order('created_at', { ascending: true }),
        sb
          .from('app_settings')
          .select('value')
          .eq('key', 'support_whatsapp_e164')
          .maybeSingle(),
      ]);

      let wa: string | null = null;
      const rawVal = waSettingRes?.data?.value;
      if (typeof rawVal === 'string' && rawVal.trim()) {
        wa = rawVal.trim();
      } else if (rawVal && typeof rawVal === 'object' && typeof rawVal.phone === 'string') {
        wa = rawVal.phone.trim();
      }

      return {
        faqs: (faqsRes.data ?? []) as SupportFaqRow[],
        guides: (guidesRes.data ?? []) as SupportGuideRow[],
        supportWhatsappE164: wa && /^\+?[1-9]\d{7,14}$/.test(wa.replace(/[\s().-]/g, '')) ? wa : null,
      };
    } catch (err) {
      console.error('getSupportPublicContentFn error:', err);
      return { faqs: [], guides: [], supportWhatsappE164: null };
    }
  }
);
