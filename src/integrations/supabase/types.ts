export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.18"
  }
  public: {
    Tables: {
      addresses: {
        Row: {
          address_line_1: string
          address_line_2: string | null
          city_id: string
          created_at: string
          id: string
          postal_code: string | null
          user_id: string
        }
        Insert: {
          address_line_1: string
          address_line_2?: string | null
          city_id: string
          created_at?: string
          id?: string
          postal_code?: string | null
          user_id: string
        }
        Update: {
          address_line_1?: string
          address_line_2?: string | null
          city_id?: string
          created_at?: string
          id?: string
          postal_code?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "addresses_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "addresses_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      app_settings: {
        Row: {
          description: string | null
          key: string
          updated_at: string
          updated_by: string | null
          value: Json
        }
        Insert: {
          description?: string | null
          key: string
          updated_at?: string
          updated_by?: string | null
          value?: Json
        }
        Update: {
          description?: string | null
          key?: string
          updated_at?: string
          updated_by?: string | null
          value?: Json
        }
        Relationships: []
      }
      attribute_definitions: {
        Row: {
          category_id: string
          created_at: string
          data_type: Database["public"]["Enums"]["attr_type"]
          description: string | null
          family_id: string | null
          help_text: string | null
          id: string
          image_media_id: string | null
          is_active: boolean
          is_filterable: boolean
          is_required: boolean
          is_searchable: boolean
          key: string
          label: string
          max_value: number | null
          min_value: number | null
          options: string[] | null
          sort_order: number
          subcategory_id: string | null
          unit: string | null
          updated_at: string
          validation: Json
        }
        Insert: {
          category_id: string
          created_at?: string
          data_type: Database["public"]["Enums"]["attr_type"]
          description?: string | null
          family_id?: string | null
          help_text?: string | null
          id?: string
          image_media_id?: string | null
          is_active?: boolean
          is_filterable?: boolean
          is_required?: boolean
          is_searchable?: boolean
          key: string
          label: string
          max_value?: number | null
          min_value?: number | null
          options?: string[] | null
          sort_order?: number
          subcategory_id?: string | null
          unit?: string | null
          updated_at?: string
          validation?: Json
        }
        Update: {
          category_id?: string
          created_at?: string
          data_type?: Database["public"]["Enums"]["attr_type"]
          description?: string | null
          family_id?: string | null
          help_text?: string | null
          id?: string
          image_media_id?: string | null
          is_active?: boolean
          is_filterable?: boolean
          is_required?: boolean
          is_searchable?: boolean
          key?: string
          label?: string
          max_value?: number | null
          min_value?: number | null
          options?: string[] | null
          sort_order?: number
          subcategory_id?: string | null
          unit?: string | null
          updated_at?: string
          validation?: Json
        }
        Relationships: [
          {
            foreignKeyName: "attribute_definitions_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "attribute_definitions_family_id_fkey"
            columns: ["family_id"]
            isOneToOne: false
            referencedRelation: "catalogue_families"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "attribute_definitions_image_media_id_fkey"
            columns: ["image_media_id"]
            isOneToOne: false
            referencedRelation: "media_assets"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "attribute_definitions_subcategory_id_fkey"
            columns: ["subcategory_id"]
            isOneToOne: false
            referencedRelation: "subcategories"
            referencedColumns: ["id"]
          },
        ]
      }
      audit_log: {
        Row: {
          action: string
          actor_id: string | null
          created_at: string
          details: Json
          entity_id: string | null
          entity_type: string
          id: string
        }
        Insert: {
          action: string
          actor_id?: string | null
          created_at?: string
          details?: Json
          entity_id?: string | null
          entity_type: string
          id?: string
        }
        Update: {
          action?: string
          actor_id?: string | null
          created_at?: string
          details?: Json
          entity_id?: string | null
          entity_type?: string
          id?: string
        }
        Relationships: []
      }
      cart_items: {
        Row: {
          created_at: string
          id: string
          listing_id: string
          quantity: number
          user_id: string
        }
        Insert: {
          created_at?: string
          id?: string
          listing_id: string
          quantity?: number
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          listing_id?: string
          quantity?: number
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "cart_items_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "cart_owner_profile_fk"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      catalogue_families: {
        Row: {
          category_id: string
          created_at: string
          id: string
          is_active: boolean
          name: string
          slug: string
          sort_order: number
          subcategory_id: string | null
          updated_at: string
        }
        Insert: {
          category_id: string
          created_at?: string
          id?: string
          is_active?: boolean
          name: string
          slug: string
          sort_order?: number
          subcategory_id?: string | null
          updated_at?: string
        }
        Update: {
          category_id?: string
          created_at?: string
          id?: string
          is_active?: boolean
          name?: string
          slug?: string
          sort_order?: number
          subcategory_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "catalogue_families_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalogue_families_subcategory_id_fkey"
            columns: ["subcategory_id"]
            isOneToOne: false
            referencedRelation: "subcategories"
            referencedColumns: ["id"]
          },
        ]
      }
      categories: {
        Row: {
          created_at: string
          id: string
          image_media_id: string | null
          is_active: boolean
          name: string
          niche_id: string
          slug: string
          sort_order: number
          updated_at: string
        }
        Insert: {
          created_at?: string
          id?: string
          image_media_id?: string | null
          is_active?: boolean
          name: string
          niche_id: string
          slug: string
          sort_order?: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: string
          image_media_id?: string | null
          is_active?: boolean
          name?: string
          niche_id?: string
          slug?: string
          sort_order?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "categories_image_media_id_fkey"
            columns: ["image_media_id"]
            isOneToOne: false
            referencedRelation: "media_assets"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "categories_niche_id_fkey"
            columns: ["niche_id"]
            isOneToOne: false
            referencedRelation: "niches"
            referencedColumns: ["id"]
          },
        ]
      }
      cities: {
        Row: {
          id: string
          latitude: number | null
          longitude: number | null
          name: string
          region_id: string
        }
        Insert: {
          id?: string
          latitude?: number | null
          longitude?: number | null
          name: string
          region_id: string
        }
        Update: {
          id?: string
          latitude?: number | null
          longitude?: number | null
          name?: string
          region_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "cities_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
        ]
      }
      countries: {
        Row: {
          code: string
          currency_code: string
          is_active: boolean
          name: string
          phone_code: string
        }
        Insert: {
          code: string
          currency_code: string
          is_active?: boolean
          name: string
          phone_code: string
        }
        Update: {
          code?: string
          currency_code?: string
          is_active?: boolean
          name?: string
          phone_code?: string
        }
        Relationships: []
      }
      currencies: {
        Row: {
          code: string
          decimals: number
          name: string
          symbol: string | null
        }
        Insert: {
          code: string
          decimals?: number
          name: string
          symbol?: string | null
        }
        Update: {
          code?: string
          decimals?: number
          name?: string
          symbol?: string | null
        }
        Relationships: []
      }
      customer_service_assignments: {
        Row: {
          agent_user_id: string
          city_ids: string[]
          country_codes: string[]
          created_at: string
          created_by: string | null
          id: string
          is_enabled: boolean
          note: string | null
          region_ids: string[]
          revoked_at: string | null
          updated_at: string
          updated_by: string | null
        }
        Insert: {
          agent_user_id: string
          city_ids?: string[]
          country_codes: string[]
          created_at?: string
          created_by?: string | null
          id?: string
          is_enabled?: boolean
          note?: string | null
          region_ids?: string[]
          revoked_at?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          agent_user_id?: string
          city_ids?: string[]
          country_codes?: string[]
          created_at?: string
          created_by?: string | null
          id?: string
          is_enabled?: boolean
          note?: string | null
          region_ids?: string[]
          revoked_at?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "customer_service_assignments_agent_user_id_fkey"
            columns: ["agent_user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_service_contact_logs: {
        Row: {
          agent_user_id: string
          channel: string
          created_at: string
          directory: string
          id: string
          note: string | null
          outcome: string
          target_user_id: string
          template_key: string | null
        }
        Insert: {
          agent_user_id: string
          channel: string
          created_at?: string
          directory: string
          id?: string
          note?: string | null
          outcome: string
          target_user_id: string
          template_key?: string | null
        }
        Update: {
          agent_user_id?: string
          channel?: string
          created_at?: string
          directory?: string
          id?: string
          note?: string | null
          outcome?: string
          target_user_id?: string
          template_key?: string | null
        }
        Relationships: []
      }
      listing_attribute_values: {
        Row: {
          attribute_id: string
          id: string
          listing_id: string
          value_bool: boolean | null
          value_number: number | null
          value_text: string | null
        }
        Insert: {
          attribute_id: string
          id?: string
          listing_id: string
          value_bool?: boolean | null
          value_number?: number | null
          value_text?: string | null
        }
        Update: {
          attribute_id?: string
          id?: string
          listing_id?: string
          value_bool?: boolean | null
          value_number?: number | null
          value_text?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "listing_attribute_values_attribute_id_fkey"
            columns: ["attribute_id"]
            isOneToOne: false
            referencedRelation: "attribute_definitions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_attribute_values_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
        ]
      }
      listing_likes: {
        Row: {
          created_at: string
          listing_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          listing_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          listing_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "listing_likes_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_likes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      listing_media: {
        Row: {
          caption: string | null
          id: string
          listing_id: string
          media_id: string
          position: number
          role: Database["public"]["Enums"]["media_role"]
        }
        Insert: {
          caption?: string | null
          id?: string
          listing_id: string
          media_id: string
          position?: number
          role: Database["public"]["Enums"]["media_role"]
        }
        Update: {
          caption?: string | null
          id?: string
          listing_id?: string
          media_id?: string
          position?: number
          role?: Database["public"]["Enums"]["media_role"]
        }
        Relationships: [
          {
            foreignKeyName: "listing_media_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_media_media_id_fkey"
            columns: ["media_id"]
            isOneToOne: false
            referencedRelation: "media_assets"
            referencedColumns: ["id"]
          },
        ]
      }
      listings: {
        Row: {
          address_line: string | null
          amount: number | null
          catalogue_family_id: string | null
          category_id: string
          city: string | null
          created_at: string
          currency_code: string
          description: string
          family_id: string | null
          fulfilment_note: string | null
          id: string
          is_starting_price: boolean
          kind: Database["public"]["Enums"]["seller_mode"]
          location_city_id: string | null
          location_country: string | null
          location_region_id: string | null
          moderation_note: string | null
          origin_country: string | null
          price_ngn: number | null
          price_unit: string | null
          published_at: string | null
          quality_score: number
          search_text: string
          search_tsv: unknown
          seller_id: string
          ships_to: string[] | null
          slug: string
          state: string | null
          status: Database["public"]["Enums"]["listing_status"]
          subcategory_id: string | null
          title: string
          updated_at: string
        }
        Insert: {
          address_line?: string | null
          amount?: number | null
          catalogue_family_id?: string | null
          category_id: string
          city?: string | null
          created_at?: string
          currency_code?: string
          description?: string
          family_id?: string | null
          fulfilment_note?: string | null
          id?: string
          is_starting_price?: boolean
          kind?: Database["public"]["Enums"]["seller_mode"]
          location_city_id?: string | null
          location_country?: string | null
          location_region_id?: string | null
          moderation_note?: string | null
          origin_country?: string | null
          price_ngn?: number | null
          price_unit?: string | null
          published_at?: string | null
          quality_score?: number
          search_text?: string
          search_tsv?: unknown
          seller_id: string
          ships_to?: string[] | null
          slug: string
          state?: string | null
          status?: Database["public"]["Enums"]["listing_status"]
          subcategory_id?: string | null
          title: string
          updated_at?: string
        }
        Update: {
          address_line?: string | null
          amount?: number | null
          catalogue_family_id?: string | null
          category_id?: string
          city?: string | null
          created_at?: string
          currency_code?: string
          description?: string
          family_id?: string | null
          fulfilment_note?: string | null
          id?: string
          is_starting_price?: boolean
          kind?: Database["public"]["Enums"]["seller_mode"]
          location_city_id?: string | null
          location_country?: string | null
          location_region_id?: string | null
          moderation_note?: string | null
          origin_country?: string | null
          price_ngn?: number | null
          price_unit?: string | null
          published_at?: string | null
          quality_score?: number
          search_text?: string
          search_tsv?: unknown
          seller_id?: string
          ships_to?: string[] | null
          slug?: string
          state?: string | null
          status?: Database["public"]["Enums"]["listing_status"]
          subcategory_id?: string | null
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "listings_catalogue_family_id_fkey"
            columns: ["catalogue_family_id"]
            isOneToOne: false
            referencedRelation: "catalogue_families"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listings_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listings_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "listings_family_id_fkey"
            columns: ["family_id"]
            isOneToOne: false
            referencedRelation: "product_families"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listings_location_city_id_fkey"
            columns: ["location_city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listings_location_country_fkey"
            columns: ["location_country"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "listings_location_region_id_fkey"
            columns: ["location_region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listings_origin_country_fkey"
            columns: ["origin_country"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "listings_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listings_subcategory_id_fkey"
            columns: ["subcategory_id"]
            isOneToOne: false
            referencedRelation: "subcategories"
            referencedColumns: ["id"]
          },
        ]
      }
      media_assets: {
        Row: {
          cloudinary_asset_id: string | null
          cloudinary_public_id: string | null
          created_at: string
          delivery_type: string
          duration_seconds: number | null
          height: number | null
          id: string
          kind: Database["public"]["Enums"]["media_kind"]
          mime_type: string
          moderation_state: string
          provider: string
          resource_type: string | null
          seller_id: string
          size_bytes: number | null
          storage_path: string
          updated_at: string
          width: number | null
        }
        Insert: {
          cloudinary_asset_id?: string | null
          cloudinary_public_id?: string | null
          created_at?: string
          delivery_type?: string
          duration_seconds?: number | null
          height?: number | null
          id?: string
          kind: Database["public"]["Enums"]["media_kind"]
          mime_type: string
          moderation_state?: string
          provider?: string
          resource_type?: string | null
          seller_id: string
          size_bytes?: number | null
          storage_path: string
          updated_at?: string
          width?: number | null
        }
        Update: {
          cloudinary_asset_id?: string | null
          cloudinary_public_id?: string | null
          created_at?: string
          delivery_type?: string
          duration_seconds?: number | null
          height?: number | null
          id?: string
          kind?: Database["public"]["Enums"]["media_kind"]
          mime_type?: string
          moderation_state?: string
          provider?: string
          resource_type?: string | null
          seller_id?: string
          size_bytes?: number | null
          storage_path?: string
          updated_at?: string
          width?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "media_assets_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      niches: {
        Row: {
          created_at: string
          description: string | null
          id: string
          is_active: boolean
          mode: Database["public"]["Enums"]["seller_mode"]
          name: string
          slug: string
          sort_order: number
          updated_at: string
        }
        Insert: {
          created_at?: string
          description?: string | null
          id?: string
          is_active?: boolean
          mode: Database["public"]["Enums"]["seller_mode"]
          name: string
          slug: string
          sort_order?: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string | null
          id?: string
          is_active?: boolean
          mode?: Database["public"]["Enums"]["seller_mode"]
          name?: string
          slug?: string
          sort_order?: number
          updated_at?: string
        }
        Relationships: []
      }
      notifications: {
        Row: {
          body: string
          created_at: string
          entity_id: string | null
          entity_type: string | null
          id: string
          read_at: string | null
          title: string
          type: string
          user_id: string
        }
        Insert: {
          body?: string
          created_at?: string
          entity_id?: string | null
          entity_type?: string | null
          id?: string
          read_at?: string | null
          title: string
          type: string
          user_id: string
        }
        Update: {
          body?: string
          created_at?: string
          entity_id?: string | null
          entity_type?: string | null
          id?: string
          read_at?: string | null
          title?: string
          type?: string
          user_id?: string
        }
        Relationships: []
      }
      payment_submissions: {
        Row: {
          account_id: string | null
          activated_at: string | null
          amount: number
          auto_activate_at: string
          created_at: string
          currency_code: string
          id: string
          plan_id: string
          processing_started_at: string
          proof_media_id: string | null
          reference: string
          review_note: string | null
          reviewed_by: string | null
          seller_id: string
          status: Database["public"]["Enums"]["payment_submission_status"]
          subscription_id: string | null
          updated_at: string
        }
        Insert: {
          account_id?: string | null
          activated_at?: string | null
          amount: number
          auto_activate_at?: string
          created_at?: string
          currency_code: string
          id?: string
          plan_id: string
          processing_started_at?: string
          proof_media_id?: string | null
          reference: string
          review_note?: string | null
          reviewed_by?: string | null
          seller_id: string
          status?: Database["public"]["Enums"]["payment_submission_status"]
          subscription_id?: string | null
          updated_at?: string
        }
        Update: {
          account_id?: string | null
          activated_at?: string | null
          amount?: number
          auto_activate_at?: string
          created_at?: string
          currency_code?: string
          id?: string
          plan_id?: string
          processing_started_at?: string
          proof_media_id?: string | null
          reference?: string
          review_note?: string | null
          reviewed_by?: string | null
          seller_id?: string
          status?: Database["public"]["Enums"]["payment_submission_status"]
          subscription_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "payment_submissions_account_id_fkey"
            columns: ["account_id"]
            isOneToOne: false
            referencedRelation: "receiving_bank_accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "payment_submissions_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "payment_submissions_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "plans"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "payment_submissions_proof_media_id_fkey"
            columns: ["proof_media_id"]
            isOneToOne: false
            referencedRelation: "media_assets"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "payment_submissions_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "payment_submissions_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "seller_subscriptions"
            referencedColumns: ["id"]
          },
        ]
      }
      plan_entitlements: {
        Row: {
          id: string
          int_value: number
          key: string
          plan_id: string
        }
        Insert: {
          id?: string
          int_value: number
          key: string
          plan_id: string
        }
        Update: {
          id?: string
          int_value?: number
          key?: string
          plan_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "plan_entitlements_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "plans"
            referencedColumns: ["id"]
          },
        ]
      }
      plans: {
        Row: {
          amount_monthly: number | null
          benefits: string[]
          code: string
          country_code: string | null
          created_at: string
          currency_code: string
          description: string | null
          features: Json
          id: string
          is_active: boolean
          is_default: boolean
          name: string
          price_ngn_monthly: number
          sort_order: number
          target_mode: Database["public"]["Enums"]["seller_mode"]
          updated_at: string
        }
        Insert: {
          amount_monthly?: number | null
          benefits?: string[]
          code: string
          country_code?: string | null
          created_at?: string
          currency_code?: string
          description?: string | null
          features?: Json
          id?: string
          is_active?: boolean
          is_default?: boolean
          name: string
          price_ngn_monthly?: number
          sort_order?: number
          target_mode?: Database["public"]["Enums"]["seller_mode"]
          updated_at?: string
        }
        Update: {
          amount_monthly?: number | null
          benefits?: string[]
          code?: string
          country_code?: string | null
          created_at?: string
          currency_code?: string
          description?: string | null
          features?: Json
          id?: string
          is_active?: boolean
          is_default?: boolean
          name?: string
          price_ngn_monthly?: number
          sort_order?: number
          target_mode?: Database["public"]["Enums"]["seller_mode"]
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "plans_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "plans_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
        ]
      }
      product_families: {
        Row: {
          created_at: string
          id: string
          name: string
          seller_id: string
          slug: string
        }
        Insert: {
          created_at?: string
          id?: string
          name: string
          seller_id: string
          slug: string
        }
        Update: {
          created_at?: string
          id?: string
          name?: string
          seller_id?: string
          slug?: string
        }
        Relationships: [
          {
            foreignKeyName: "product_families_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      profiles: {
        Row: {
          created_at: string
          display_name: string | null
          id: string
          locale: string
          phone: string | null
          timezone: string
          updated_at: string
        }
        Insert: {
          created_at?: string
          display_name?: string | null
          id: string
          locale?: string
          phone?: string | null
          timezone?: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          display_name?: string | null
          id?: string
          locale?: string
          phone?: string | null
          timezone?: string
          updated_at?: string
        }
        Relationships: []
      }
      receiving_bank_accounts: {
        Row: {
          account_name: string
          account_number: string
          bank_name: string
          country_code: string | null
          created_at: string
          currency_code: string
          id: string
          instructions: string | null
          is_active: boolean
          sort_order: number
          updated_at: string
        }
        Insert: {
          account_name: string
          account_number: string
          bank_name: string
          country_code?: string | null
          created_at?: string
          currency_code?: string
          id?: string
          instructions?: string | null
          is_active?: boolean
          sort_order?: number
          updated_at?: string
        }
        Update: {
          account_name?: string
          account_number?: string
          bank_name?: string
          country_code?: string | null
          created_at?: string
          currency_code?: string
          id?: string
          instructions?: string | null
          is_active?: boolean
          sort_order?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "receiving_bank_accounts_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "receiving_bank_accounts_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
        ]
      }
      regions: {
        Row: {
          code: string
          country_code: string
          id: string
          name: string
        }
        Insert: {
          code: string
          country_code: string
          id?: string
          name: string
        }
        Update: {
          code?: string
          country_code?: string
          id?: string
          name?: string
        }
        Relationships: [
          {
            foreignKeyName: "regions_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
        ]
      }
      saved_items: {
        Row: {
          created_at: string
          id: string
          listing_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          id?: string
          listing_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          listing_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "saved_items_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
        ]
      }
      search_synonyms: {
        Row: {
          created_at: string
          expansions: string[]
          id: string
          term: string
        }
        Insert: {
          created_at?: string
          expansions: string[]
          id?: string
          term: string
        }
        Update: {
          created_at?: string
          expansions?: string[]
          id?: string
          term?: string
        }
        Relationships: []
      }
      seller_follows: {
        Row: {
          created_at: string
          seller_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          seller_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          seller_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "seller_follows_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seller_follows_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      seller_subscriptions: {
        Row: {
          change_reason: string | null
          created_at: string
          ended_at: string | null
          expires_at: string | null
          id: string
          plan_id: string
          seller_id: string
          starts_at: string
          status: Database["public"]["Enums"]["subscription_status"]
        }
        Insert: {
          change_reason?: string | null
          created_at?: string
          ended_at?: string | null
          expires_at?: string | null
          id?: string
          plan_id: string
          seller_id: string
          starts_at?: string
          status?: Database["public"]["Enums"]["subscription_status"]
        }
        Update: {
          change_reason?: string | null
          created_at?: string
          ended_at?: string | null
          expires_at?: string | null
          id?: string
          plan_id?: string
          seller_id?: string
          starts_at?: string
          status?: Database["public"]["Enums"]["subscription_status"]
        }
        Relationships: [
          {
            foreignKeyName: "seller_subscriptions_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "plans"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seller_subscriptions_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      sellers: {
        Row: {
          city_id: string | null
          country_code: string
          created_at: string
          id: string
          is_verified: boolean
          mode: Database["public"]["Enums"]["seller_mode"]
          niche_id: string
          owner_id: string
          plan_id: string | null
          region_id: string | null
          status: Database["public"]["Enums"]["seller_status"]
          updated_at: string
          whatsapp_e164: string
        }
        Insert: {
          city_id?: string | null
          country_code?: string
          created_at?: string
          id?: string
          is_verified?: boolean
          mode: Database["public"]["Enums"]["seller_mode"]
          niche_id: string
          owner_id: string
          plan_id?: string | null
          region_id?: string | null
          status?: Database["public"]["Enums"]["seller_status"]
          updated_at?: string
          whatsapp_e164: string
        }
        Update: {
          city_id?: string | null
          country_code?: string
          created_at?: string
          id?: string
          is_verified?: boolean
          mode?: Database["public"]["Enums"]["seller_mode"]
          niche_id?: string
          owner_id?: string
          plan_id?: string | null
          region_id?: string | null
          status?: Database["public"]["Enums"]["seller_status"]
          updated_at?: string
          whatsapp_e164?: string
        }
        Relationships: [
          {
            foreignKeyName: "sellers_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sellers_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "sellers_niche_id_fkey"
            columns: ["niche_id"]
            isOneToOne: false
            referencedRelation: "niches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sellers_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "plans"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sellers_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
        ]
      }
      service_attribute_values: {
        Row: {
          attribute_id: string
          id: string
          service_id: string
          value_bool: boolean | null
          value_number: number | null
          value_text: string | null
        }
        Insert: {
          attribute_id: string
          id?: string
          service_id: string
          value_bool?: boolean | null
          value_number?: number | null
          value_text?: string | null
        }
        Update: {
          attribute_id?: string
          id?: string
          service_id?: string
          value_bool?: boolean | null
          value_number?: number | null
          value_text?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "service_attribute_values_attribute_id_fkey"
            columns: ["attribute_id"]
            isOneToOne: false
            referencedRelation: "attribute_definitions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "service_attribute_values_service_id_fkey"
            columns: ["service_id"]
            isOneToOne: false
            referencedRelation: "services"
            referencedColumns: ["id"]
          },
        ]
      }
      service_media: {
        Row: {
          caption: string | null
          id: string
          media_id: string
          position: number
          service_id: string
        }
        Insert: {
          caption?: string | null
          id?: string
          media_id: string
          position?: number
          service_id: string
        }
        Update: {
          caption?: string | null
          id?: string
          media_id?: string
          position?: number
          service_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "service_media_media_id_fkey"
            columns: ["media_id"]
            isOneToOne: false
            referencedRelation: "media_assets"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "service_media_service_id_fkey"
            columns: ["service_id"]
            isOneToOne: false
            referencedRelation: "services"
            referencedColumns: ["id"]
          },
        ]
      }
      service_requests: {
        Row: {
          buyer_id: string
          created_at: string
          id: string
          message: string
          scheduled_at: string | null
          service_id: string
          status: Database["public"]["Enums"]["request_status"]
          updated_at: string
        }
        Insert: {
          buyer_id: string
          created_at?: string
          id?: string
          message?: string
          scheduled_at?: string | null
          service_id: string
          status?: Database["public"]["Enums"]["request_status"]
          updated_at?: string
        }
        Update: {
          buyer_id?: string
          created_at?: string
          id?: string
          message?: string
          scheduled_at?: string | null
          service_id?: string
          status?: Database["public"]["Enums"]["request_status"]
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "service_requests_service_id_fkey"
            columns: ["service_id"]
            isOneToOne: false
            referencedRelation: "services"
            referencedColumns: ["id"]
          },
        ]
      }
      services: {
        Row: {
          amount: number | null
          category_id: string
          city: string | null
          country_code: string | null
          created_at: string
          currency_code: string
          description: string
          id: string
          is_starting_price: boolean
          moderation_note: string | null
          price: number | null
          price_unit: string | null
          published_at: string | null
          seller_id: string
          slug: string
          state: string | null
          status: Database["public"]["Enums"]["listing_status"]
          subcategory_id: string | null
          title: string
          updated_at: string
        }
        Insert: {
          amount?: number | null
          category_id: string
          city?: string | null
          country_code?: string | null
          created_at?: string
          currency_code?: string
          description?: string
          id?: string
          is_starting_price?: boolean
          moderation_note?: string | null
          price?: number | null
          price_unit?: string | null
          published_at?: string | null
          seller_id: string
          slug: string
          state?: string | null
          status?: Database["public"]["Enums"]["listing_status"]
          subcategory_id?: string | null
          title: string
          updated_at?: string
        }
        Update: {
          amount?: number | null
          category_id?: string
          city?: string | null
          country_code?: string | null
          created_at?: string
          currency_code?: string
          description?: string
          id?: string
          is_starting_price?: boolean
          moderation_note?: string | null
          price?: number | null
          price_unit?: string | null
          published_at?: string | null
          seller_id?: string
          slug?: string
          state?: string | null
          status?: Database["public"]["Enums"]["listing_status"]
          subcategory_id?: string | null
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "services_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "services_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "services_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "services_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "services_subcategory_id_fkey"
            columns: ["subcategory_id"]
            isOneToOne: false
            referencedRelation: "subcategories"
            referencedColumns: ["id"]
          },
        ]
      }
      storefronts: {
        Row: {
          address_line: string | null
          avatar_media_id: string | null
          bio: string | null
          city: string | null
          city_id: string | null
          country_code: string
          cover_media_id: string | null
          created_at: string
          display_name: string
          id: string
          identity_type: string
          logo_path: string | null
          region_id: string | null
          seller_id: string
          slug: string
          state: string | null
          tagline: string | null
          updated_at: string
        }
        Insert: {
          address_line?: string | null
          avatar_media_id?: string | null
          bio?: string | null
          city?: string | null
          city_id?: string | null
          country_code?: string
          cover_media_id?: string | null
          created_at?: string
          display_name: string
          id?: string
          identity_type?: string
          logo_path?: string | null
          region_id?: string | null
          seller_id: string
          slug: string
          state?: string | null
          tagline?: string | null
          updated_at?: string
        }
        Update: {
          address_line?: string | null
          avatar_media_id?: string | null
          bio?: string | null
          city?: string | null
          city_id?: string | null
          country_code?: string
          cover_media_id?: string | null
          created_at?: string
          display_name?: string
          id?: string
          identity_type?: string
          logo_path?: string | null
          region_id?: string | null
          seller_id?: string
          slug?: string
          state?: string | null
          tagline?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "storefronts_avatar_media_id_fkey"
            columns: ["avatar_media_id"]
            isOneToOne: false
            referencedRelation: "media_assets"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "storefronts_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "storefronts_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "storefronts_cover_media_id_fkey"
            columns: ["cover_media_id"]
            isOneToOne: false
            referencedRelation: "media_assets"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "storefronts_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "storefronts_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: true
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      subcategories: {
        Row: {
          category_id: string
          created_at: string
          id: string
          is_active: boolean
          name: string
          slug: string
          sort_order: number
          updated_at: string
        }
        Insert: {
          category_id: string
          created_at?: string
          id?: string
          is_active?: boolean
          name: string
          slug: string
          sort_order?: number
          updated_at?: string
        }
        Update: {
          category_id?: string
          created_at?: string
          id?: string
          is_active?: boolean
          name?: string
          slug?: string
          sort_order?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "subcategories_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
        ]
      }
      subscription_history: {
        Row: {
          actor_id: string
          created_at: string
          from_status: Database["public"]["Enums"]["subscription_status"] | null
          id: string
          reason: string
          seller_id: string
          subscription_id: string
          to_status: Database["public"]["Enums"]["subscription_status"]
        }
        Insert: {
          actor_id: string
          created_at?: string
          from_status?:
            | Database["public"]["Enums"]["subscription_status"]
            | null
          id?: string
          reason: string
          seller_id: string
          subscription_id: string
          to_status: Database["public"]["Enums"]["subscription_status"]
        }
        Update: {
          actor_id?: string
          created_at?: string
          from_status?:
            | Database["public"]["Enums"]["subscription_status"]
            | null
          id?: string
          reason?: string
          seller_id?: string
          subscription_id?: string
          to_status?: Database["public"]["Enums"]["subscription_status"]
        }
        Relationships: [
          {
            foreignKeyName: "subscription_history_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "subscription_history_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "seller_subscriptions"
            referencedColumns: ["id"]
          },
        ]
      }
      user_roles: {
        Row: {
          created_at: string
          id: string
          role: Database["public"]["Enums"]["app_role"]
          user_id: string
        }
        Insert: {
          created_at?: string
          id?: string
          role: Database["public"]["Enums"]["app_role"]
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          role?: Database["public"]["Enums"]["app_role"]
          user_id?: string
        }
        Relationships: []
      }
      verification_history: {
        Row: {
          created_at: string
          decision: string
          evidence_snapshot: Json | null
          id: string
          reason: string
          request_id: string
          reviewer_id: string
          seller_id: string
        }
        Insert: {
          created_at?: string
          decision: string
          evidence_snapshot?: Json | null
          id?: string
          reason: string
          request_id: string
          reviewer_id: string
          seller_id: string
        }
        Update: {
          created_at?: string
          decision?: string
          evidence_snapshot?: Json | null
          id?: string
          reason?: string
          request_id?: string
          reviewer_id?: string
          seller_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "verification_history_request_id_fkey"
            columns: ["request_id"]
            isOneToOne: false
            referencedRelation: "verification_requests"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "verification_history_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      verification_requests: {
        Row: {
          created_at: string
          evidence: Json
          id: string
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          seller_id: string
          status: Database["public"]["Enums"]["verification_status"]
          workflow_state: string
        }
        Insert: {
          created_at?: string
          evidence?: Json
          id?: string
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          seller_id: string
          status?: Database["public"]["Enums"]["verification_status"]
          workflow_state?: string
        }
        Update: {
          created_at?: string
          evidence?: Json
          id?: string
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          seller_id?: string
          status?: Database["public"]["Enums"]["verification_status"]
          workflow_state?: string
        }
        Relationships: [
          {
            foreignKeyName: "verification_requests_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      _cs_account_location: {
        Args: { p_user: string }
        Returns: {
          city_id: string
          country_code: string
          region_id: string
        }[]
      }
      _cs_in_scope: {
        Args: {
          a: Database["public"]["Tables"]["customer_service_assignments"]["Row"]
          p_city: string
          p_country: string
          p_region: string
        }
        Returns: boolean
      }
      _cs_my_assignment: {
        Args: never
        Returns: {
          agent_user_id: string
          city_ids: string[]
          country_codes: string[]
          created_at: string
          created_by: string | null
          id: string
          is_enabled: boolean
          note: string | null
          region_ids: string[]
          revoked_at: string | null
          updated_at: string
          updated_by: string | null
        }
        SetofOptions: {
          from: "*"
          to: "customer_service_assignments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _cs_target_directory: {
        Args: {
          a: Database["public"]["Tables"]["customer_service_assignments"]["Row"]
          p_target: string
        }
        Returns: string
      }
      activate_subscription_submission: {
        Args: {
          p_actor_id?: string
          p_reason?: string
          p_submission_id: string
        }
        Returns: string
      }
      admin_list_accounts: {
        Args: { p_limit?: number; p_offset?: number; p_q?: string }
        Returns: {
          created_at: string
          display_name: string
          email: string
          is_admin: boolean
          mode: Database["public"]["Enums"]["seller_mode"]
          plan_name: string
          seller_id: string
          seller_status: Database["public"]["Enums"]["seller_status"]
          store_name: string
          store_slug: string
          total_count: number
          user_id: string
        }[]
      }
      admin_list_customer_service_assignments: {
        Args: never
        Returns: {
          agent_user_id: string
          city_ids: string[]
          city_names: string[]
          contacts_30d: number
          country_codes: string[]
          display_name: string
          email: string
          is_enabled: boolean
          note: string
          region_ids: string[]
          region_names: string[]
          updated_at: string
        }[]
      }
      admin_moderate: {
        Args: { p_action: string; p_id: string; p_kind: string; p_note: string }
        Returns: string
      }
      admin_overview: { Args: { p_days?: number }; Returns: Json }
      admin_revoke_customer_service_assignment: {
        Args: { p_reason?: string; p_user: string }
        Returns: undefined
      }
      admin_set_customer_service_assignment: {
        Args: {
          p_city_ids?: string[]
          p_country_codes: string[]
          p_note?: string
          p_region_ids?: string[]
          p_user: string
        }
        Returns: string
      }
      admin_set_seller_status: {
        Args: {
          p_reason: string
          p_seller: string
          p_status: Database["public"]["Enums"]["seller_status"]
        }
        Returns: undefined
      }
      admin_subscription_change: {
        Args: {
          p_cancel?: string
          p_expires: string
          p_plan: string
          p_reason: string
          p_seller: string
        }
        Returns: string
      }
      admin_taxonomy_usage: {
        Args: never
        Returns: {
          entity_id: string
          listings: number
          services: number
        }[]
      }
      check_and_activate_due_submissions: {
        Args: { p_seller_id?: string }
        Returns: number
      }
      create_global_seller_identity: {
        Args: {
          p_bio?: string
          p_city: string
          p_city_id?: string
          p_country: string
          p_display_name: string
          p_identity: string
          p_mode: Database["public"]["Enums"]["seller_mode"]
          p_niche_id: string
          p_region_id?: string
          p_slug: string
          p_state: string
          p_tagline?: string
          p_whatsapp: string
        }
        Returns: string
      }
      create_seller_identity: {
        Args: {
          p_bio?: string
          p_city: string
          p_display_name: string
          p_identity: string
          p_mode: Database["public"]["Enums"]["seller_mode"]
          p_niche_id: string
          p_slug: string
          p_state: string
          p_tagline?: string
          p_whatsapp: string
        }
        Returns: string
      }
      customer_service_contact_history: {
        Args: { p_limit?: number; p_target: string }
        Returns: {
          agent_name: string
          channel: string
          created_at: string
          id: string
          note: string
          outcome: string
          template_key: string
        }[]
      }
      customer_service_directory: {
        Args: {
          p_directory: string
          p_limit?: number
          p_offset?: number
          p_q?: string
        }
        Returns: {
          city_name: string
          country_code: string
          directory: string
          display_name: string
          draft_count: number
          email: string
          has_avatar: boolean
          has_bio: boolean
          has_cover: boolean
          has_location: boolean
          is_verified: boolean
          joined_at: string
          last_channel: string
          last_contact_at: string
          last_outcome: string
          phone: string
          published_count: number
          region_name: string
          rejected_count: number
          seller_status: string
          store_name: string
          store_slug: string
          total_count: number
          user_id: string
        }[]
      }
      customer_service_log_contact: {
        Args: {
          p_channel: string
          p_note?: string
          p_outcome: string
          p_target: string
          p_template?: string
        }
        Returns: string
      }
      has_role: {
        Args: {
          _role: Database["public"]["Enums"]["app_role"]
          _user_id: string
        }
        Returns: boolean
      }
      is_admin: { Args: never; Returns: boolean }
      listing_is_public: { Args: { _listing: string }; Returns: boolean }
      media_is_public: { Args: { _path: string }; Returns: boolean }
      media_reference_count: { Args: { _media: string }; Returns: number }
      my_customer_service_assignment: {
        Args: never
        Returns: {
          city_names: string[]
          country_codes: string[]
          is_agent: boolean
          region_names: string[]
        }[]
      }
      nearest_city: {
        Args: { p_lat: number; p_lng: number }
        Returns: {
          city_id: string
          country_code: string
          km: number
          name: string
          region_id: string
        }[]
      }
      onboard_seller: {
        Args: {
          p_city: string
          p_display_name: string
          p_mode: Database["public"]["Enums"]["seller_mode"]
          p_niche_id: string
          p_state: string
          p_tagline?: string
          p_whatsapp: string
        }
        Returns: string
      }
      owns_listing: { Args: { _listing: string }; Returns: boolean }
      owns_seller: { Args: { _seller: string }; Returns: boolean }
      product_like_count: { Args: { p_listing: string }; Returns: number }
      recommend_listings: {
        Args: { p_city?: string; p_limit?: number; p_listing?: string }
        Returns: {
          listing_id: string
          score: number
        }[]
      }
      review_verification: {
        Args: { p_decision: string; p_reason: string; p_request: string }
        Returns: undefined
      }
      search_directory: {
        Args: {
          p_category?: string
          p_city?: string
          p_kind?: string
          p_limit?: number
          p_niche?: string
          p_offset?: number
          p_query?: string
        }
        Returns: {
          amount: number
          city: string
          currency_code: string
          description: string
          id: string
          kind: string
          score: number
          seller_slug: string
          slug: string
          state: string
          title: string
          total_count: number
        }[]
      }
      search_listings: {
        Args: {
          p_category?: string
          p_city?: string
          p_kind?: Database["public"]["Enums"]["seller_mode"]
          p_limit?: number
          p_max?: number
          p_min?: number
          p_niche?: string
          p_offset?: number
          p_state?: string
          p_subcategory?: string
          q?: string
        }
        Returns: {
          category_name: string
          city: string
          is_starting_price: boolean
          listing_id: string
          match_reason: string
          price_ngn: number
          price_unit: string
          primary_path: string
          score: number
          seller_name: string
          seller_slug: string
          seller_verified: boolean
          slug: string
          state: string
          subcategory_name: string
          title: string
          total_count: number
        }[]
      }
      seller_entitlement: {
        Args: { _key: string; _seller: string }
        Returns: number
      }
      seller_is_public: { Args: { _seller: string }; Returns: boolean }
      showroom_facets: {
        Args: { p_seller: string }
        Returns: {
          category_id: string
          category_name: string
          category_slug: string
          listings: number
          subcategory_id: string
          subcategory_name: string
          subcategory_slug: string
        }[]
      }
      showroom_follower_count: { Args: { p_seller: string }; Returns: number }
      slugify: { Args: { t: string }; Returns: string }
      update_showroom_profile: {
        Args: {
          p_bio: string
          p_city?: string
          p_country: string
          p_name: string
          p_region?: string
          p_seller: string
          p_whatsapp: string
        }
        Returns: undefined
      }
      validate_attribute_value: {
        Args: {
          a: Database["public"]["Tables"]["attribute_definitions"]["Row"]
          v_bool: boolean
          v_number: number
          v_text: string
        }
        Returns: undefined
      }
      write_audit: {
        Args: { _action: string; _details: Json; _entity: string; _id: string }
        Returns: undefined
      }
    }
    Enums: {
      app_role: "admin" | "moderator"
      attr_type:
        | "text"
        | "number"
        | "select"
        | "boolean"
        | "decimal"
        | "multiselect"
        | "measurement"
        | "date"
      listing_status: "draft" | "published" | "archived" | "rejected"
      media_kind: "image" | "video"
      media_role: "primary" | "gallery" | "installation" | "portfolio"
      payment_submission_status:
        | "pending"
        | "processing"
        | "active"
        | "rejected"
        | "cancelled"
      request_status:
        | "pending"
        | "accepted"
        | "declined"
        | "completed"
        | "cancelled"
      seller_mode: "product" | "service"
      seller_status: "active" | "suspended"
      subscription_status: "active" | "expired" | "cancelled"
      verification_status: "pending" | "approved" | "rejected"
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {
      app_role: ["admin", "moderator"],
      attr_type: [
        "text",
        "number",
        "select",
        "boolean",
        "decimal",
        "multiselect",
        "measurement",
        "date",
      ],
      listing_status: ["draft", "published", "archived", "rejected"],
      media_kind: ["image", "video"],
      media_role: ["primary", "gallery", "installation", "portfolio"],
      payment_submission_status: [
        "pending",
        "processing",
        "active",
        "rejected",
        "cancelled",
      ],
      request_status: [
        "pending",
        "accepted",
        "declined",
        "completed",
        "cancelled",
      ],
      seller_mode: ["product", "service"],
      seller_status: ["active", "suspended"],
      subscription_status: ["active", "expired", "cancelled"],
      verification_status: ["pending", "approved", "rejected"],
    },
  },
} as const
