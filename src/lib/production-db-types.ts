import type { Database, Json } from '@/integrations/supabase/types';

type PublicSchema = Database['public'];
type SellerTable = PublicSchema['Tables']['sellers'];

/** Narrow migration-backed additions not yet present in the managed generated types.
 * This changes TypeScript contracts only, never the connection, credentials or RLS.
 * Remove additions as generated types catch up to migrations 0036, 0087–0090.
 */
export type PublicReadDatabase = Omit<Database, 'public'> & {
  public: Omit<PublicSchema, 'Tables' | 'Functions'> & {
    Tables: Omit<PublicSchema['Tables'], 'sellers'> & {
      sellers: Omit<SellerTable, 'Row' | 'Insert' | 'Update'> & {
        Row: SellerTable['Row'] & { call_phone_e164: string | null };
        Insert: SellerTable['Insert'] & { call_phone_e164?: string | null };
        Update: SellerTable['Update'] & { call_phone_e164?: string | null };
      };
      marketplace_events: {
        Row: {
          id: string;
          created_at: string;
          event_type: string;
          entity_type: string;
          entity_id: string | null;
          seller_id: string | null;
          search_event_id: string | null;
          rank_position: number | null;
          source_component: string | null;
          referrer_source: string | null;
          session_id: string;
          user_id: string | null;
          metadata: Json;
        };
        Insert: {
          id?: string;
          created_at?: string;
          event_type: string;
          entity_type: string;
          entity_id?: string | null;
          seller_id?: string | null;
          search_event_id?: string | null;
          rank_position?: number | null;
          source_component?: string | null;
          referrer_source?: string | null;
          session_id: string;
          user_id?: string | null;
          metadata?: Json;
        };
        Update: never;
        Relationships: [];
      };
    };
    Functions: PublicSchema['Functions'] & {
      admin_whatsapp_engagement_analytics: { Args: AnalyticsRange; Returns: Json };
      admin_contact_channel_summary: { Args: AnalyticsRange; Returns: Json };
    };
  };
};

type AnalyticsRange = {
  p_start?: string;
  p_end?: string;
  p_limit?: number;
  p_offset?: number;
};