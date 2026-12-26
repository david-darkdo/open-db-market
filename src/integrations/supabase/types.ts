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
        ComputedFields: never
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
          value: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          description?: string | null
          key: string
          updated_at?: string
          updated_by?: string | null
          value?: NonNullable<Json>
        }
        Update: {
          description?: string | null
          key?: string
          updated_at?: string
          updated_by?: string | null
          value?: NonNullable<Json>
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
          validation: NonNullable<Json>
        }
        ComputedFields: never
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
          validation?: NonNullable<Json>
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
          validation?: NonNullable<Json>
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
          details: NonNullable<Json>
          entity_id: string | null
          entity_type: string
          id: string
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id?: string | null
          created_at?: string
          details?: NonNullable<Json>
          entity_id?: string | null
          entity_type: string
          id?: string
        }
        Update: {
          action?: string
          actor_id?: string | null
          created_at?: string
          details?: NonNullable<Json>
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
        ComputedFields: never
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
        ComputedFields: never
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
      catalogue_taxonomy_aliases: {
        Row: {
          created_at: string
          entity_id: string
          entity_type: string
          id: string
          is_active: boolean
          locale: string
          normalized_term: string
          notes: string | null
          term: string
          term_type: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          entity_id: string
          entity_type: string
          id?: string
          is_active?: boolean
          locale?: string
          normalized_term: string
          notes?: string | null
          term: string
          term_type?: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          entity_id?: string
          entity_type?: string
          id?: string
          is_active?: boolean
          locale?: string
          normalized_term?: string
          notes?: string | null
          term?: string
          term_type?: string
          updated_at?: string
        }
        Relationships: []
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
        ComputedFields: never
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
          aliases: string[] | null
          bbox: Json | null
          data_source: string | null
          feature_code: string | null
          id: string
          is_active: boolean
          is_approximate: boolean
          is_major_hub: boolean
          latitude: number | null
          longitude: number | null
          metro_city_id: string | null
          name: string
          population: number | null
          region_id: string
          slug: string | null
          source_id: string | null
          source_name: string | null
          source_updated_at: string | null
          subregion_id: string | null
          timezone: string | null
        }
        ComputedFields: never
        Insert: {
          aliases?: string[] | null
          bbox?: Json | null
          data_source?: string | null
          feature_code?: string | null
          id?: string
          is_active?: boolean
          is_approximate?: boolean
          is_major_hub?: boolean
          latitude?: number | null
          longitude?: number | null
          metro_city_id?: string | null
          name: string
          population?: number | null
          region_id: string
          slug?: string | null
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
          subregion_id?: string | null
          timezone?: string | null
        }
        Update: {
          aliases?: string[] | null
          bbox?: Json | null
          data_source?: string | null
          feature_code?: string | null
          id?: string
          is_active?: boolean
          is_approximate?: boolean
          is_major_hub?: boolean
          latitude?: number | null
          longitude?: number | null
          metro_city_id?: string | null
          name?: string
          population?: number | null
          region_id?: string
          slug?: string | null
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
          subregion_id?: string | null
          timezone?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "cities_metro_city_id_fkey"
            columns: ["metro_city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "cities_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "cities_subregion_id_fkey"
            columns: ["subregion_id"]
            isOneToOne: false
            referencedRelation: "subregions"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_activity_rules: {
        Row: {
          activity_key: string
          coin_amount: number
          country_code: string
          created_at: string
          description: string | null
          effective_from: string
          effective_to: string | null
          id: string
          is_active: boolean
          name: string
          rule_kind: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          activity_key: string
          coin_amount?: number
          country_code?: string
          created_at?: string
          description?: string | null
          effective_from?: string
          effective_to?: string | null
          id?: string
          is_active?: boolean
          name: string
          rule_kind: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          activity_key?: string
          coin_amount?: number
          country_code?: string
          created_at?: string
          description?: string | null
          effective_from?: string
          effective_to?: string | null
          id?: string
          is_active?: boolean
          name?: string
          rule_kind?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "coin_activity_rules_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_audit_logs: {
        Row: {
          action: string
          admin_id: string
          created_at: string
          id: string
          new_data: Json | null
          previous_data: Json | null
          reason: string
          target_id: string
          target_type: string
        }
        ComputedFields: never
        Insert: {
          action: string
          admin_id: string
          created_at?: string
          id?: string
          new_data?: Json | null
          previous_data?: Json | null
          reason: string
          target_id: string
          target_type: string
        }
        Update: {
          action?: string
          admin_id?: string
          created_at?: string
          id?: string
          new_data?: Json | null
          previous_data?: Json | null
          reason?: string
          target_id?: string
          target_type?: string
        }
        Relationships: [
          {
            foreignKeyName: "coin_audit_logs_admin_id_fkey"
            columns: ["admin_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_campaign_items: {
        Row: {
          campaign_id: string
          created_at: string
          id: string
          listing_id: string
        }
        ComputedFields: never
        Insert: {
          campaign_id: string
          created_at?: string
          id?: string
          listing_id: string
        }
        Update: {
          campaign_id?: string
          created_at?: string
          id?: string
          listing_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "coin_campaign_items_campaign_id_fkey"
            columns: ["campaign_id"]
            isOneToOne: false
            referencedRelation: "coin_campaigns"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaign_items_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_campaign_quotes: {
        Row: {
          country_code: string
          created_at: string
          estimated_click_coin_cost: number
          expires_at: string
          geo_scope_level: string
          id: string
          objective: string
          pricing_snapshot: NonNullable<Json>
          product_quantity: number
          quote_hash: string
          required_starting_coins: number
          rule_id: string
          selected_listing_ids: string[]
          seller_id: string
          status: string
          target_category_id: string
          target_city_id: string | null
          target_country_code: string
          target_locality_id: string | null
          target_region_id: string | null
          user_id: string
          wallet_id: string
        }
        ComputedFields: never
        Insert: {
          country_code: string
          created_at?: string
          estimated_click_coin_cost: number
          expires_at: string
          geo_scope_level: string
          id?: string
          objective: string
          pricing_snapshot: NonNullable<Json>
          product_quantity: number
          quote_hash: string
          required_starting_coins: number
          rule_id: string
          selected_listing_ids: string[]
          seller_id: string
          status?: string
          target_category_id: string
          target_city_id?: string | null
          target_country_code: string
          target_locality_id?: string | null
          target_region_id?: string | null
          user_id: string
          wallet_id: string
        }
        Update: {
          country_code?: string
          created_at?: string
          estimated_click_coin_cost?: number
          expires_at?: string
          geo_scope_level?: string
          id?: string
          objective?: string
          pricing_snapshot?: NonNullable<Json>
          product_quantity?: number
          quote_hash?: string
          required_starting_coins?: number
          rule_id?: string
          selected_listing_ids?: string[]
          seller_id?: string
          status?: string
          target_category_id?: string
          target_city_id?: string | null
          target_country_code?: string
          target_locality_id?: string | null
          target_region_id?: string | null
          user_id?: string
          wallet_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "coin_campaign_quotes_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "coin_campaign_quotes_rule_id_fkey"
            columns: ["rule_id"]
            isOneToOne: false
            referencedRelation: "coin_campaign_rules"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaign_quotes_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaign_quotes_target_category_id_fkey"
            columns: ["target_category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaign_quotes_target_city_id_fkey"
            columns: ["target_city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaign_quotes_target_country_code_fkey"
            columns: ["target_country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "coin_campaign_quotes_target_locality_id_fkey"
            columns: ["target_locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaign_quotes_target_region_id_fkey"
            columns: ["target_region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaign_quotes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaign_quotes_wallet_id_fkey"
            columns: ["wallet_id"]
            isOneToOne: false
            referencedRelation: "wallets"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_campaign_rules: {
        Row: {
          click_coin_cost: number | null
          country_code: string
          created_at: string
          effective_from: string
          effective_to: string | null
          geo_scope_level: string
          id: string
          is_active: boolean
          max_products_allowed: number
          min_starting_coins_base: number | null
          objective: string
          per_product_coins_increment: number
          quote_ttl_minutes: number
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          click_coin_cost?: number | null
          country_code: string
          created_at?: string
          effective_from?: string
          effective_to?: string | null
          geo_scope_level: string
          id?: string
          is_active?: boolean
          max_products_allowed?: number
          min_starting_coins_base?: number | null
          objective: string
          per_product_coins_increment?: number
          quote_ttl_minutes?: number
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          click_coin_cost?: number | null
          country_code?: string
          created_at?: string
          effective_from?: string
          effective_to?: string | null
          geo_scope_level?: string
          id?: string
          is_active?: boolean
          max_products_allowed?: number
          min_starting_coins_base?: number | null
          objective?: string
          per_product_coins_increment?: number
          quote_ttl_minutes?: number
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "coin_campaign_rules_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "coin_campaign_rules_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_campaigns: {
        Row: {
          budget_coins: number
          country_code: string
          created_at: string
          geo_scope_level: string
          id: string
          objective: string
          product_quantity: number
          quote_id: string
          remaining_budget_coins: number
          required_starting_coins: number
          seller_id: string
          status: string
          target_category_id: string
          target_city_id: string | null
          target_country_code: string
          target_locality_id: string | null
          target_region_id: string | null
          title: string | null
          updated_at: string
          user_id: string
          wallet_id: string
        }
        ComputedFields: never
        Insert: {
          budget_coins: number
          country_code: string
          created_at?: string
          geo_scope_level: string
          id?: string
          objective: string
          product_quantity: number
          quote_id: string
          remaining_budget_coins: number
          required_starting_coins: number
          seller_id: string
          status?: string
          target_category_id: string
          target_city_id?: string | null
          target_country_code: string
          target_locality_id?: string | null
          target_region_id?: string | null
          title?: string | null
          updated_at?: string
          user_id: string
          wallet_id: string
        }
        Update: {
          budget_coins?: number
          country_code?: string
          created_at?: string
          geo_scope_level?: string
          id?: string
          objective?: string
          product_quantity?: number
          quote_id?: string
          remaining_budget_coins?: number
          required_starting_coins?: number
          seller_id?: string
          status?: string
          target_category_id?: string
          target_city_id?: string | null
          target_country_code?: string
          target_locality_id?: string | null
          target_region_id?: string | null
          title?: string | null
          updated_at?: string
          user_id?: string
          wallet_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "coin_campaigns_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "coin_campaigns_quote_id_fkey"
            columns: ["quote_id"]
            isOneToOne: true
            referencedRelation: "coin_campaign_quotes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaigns_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaigns_target_category_id_fkey"
            columns: ["target_category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaigns_target_city_id_fkey"
            columns: ["target_city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaigns_target_country_code_fkey"
            columns: ["target_country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "coin_campaigns_target_locality_id_fkey"
            columns: ["target_locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaigns_target_region_id_fkey"
            columns: ["target_region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaigns_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_campaigns_wallet_id_fkey"
            columns: ["wallet_id"]
            isOneToOne: false
            referencedRelation: "wallets"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_click_pricing: {
        Row: {
          action_key: string
          coin_cost: number | null
          country_code: string
          created_at: string
          description: string | null
          display_name: string
          effective_from: string
          effective_to: string | null
          id: string
          is_active: boolean
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          action_key: string
          coin_cost?: number | null
          country_code: string
          created_at?: string
          description?: string | null
          display_name: string
          effective_from?: string
          effective_to?: string | null
          id?: string
          is_active?: boolean
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          action_key?: string
          coin_cost?: number | null
          country_code?: string
          created_at?: string
          description?: string | null
          display_name?: string
          effective_from?: string
          effective_to?: string | null
          id?: string
          is_active?: boolean
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "coin_click_pricing_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "coin_click_pricing_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_currency_rates: {
        Row: {
          country_code: string
          created_at: string
          currency_code: string
          currency_symbol: string
          effective_from: string
          effective_to: string | null
          id: string
          is_active: boolean
          max_coins_purchase: number | null
          min_coins_purchase: number
          price_per_coin: number
          promotions_enabled: boolean
          purchases_enabled: boolean
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          country_code: string
          created_at?: string
          currency_code: string
          currency_symbol?: string
          effective_from?: string
          effective_to?: string | null
          id?: string
          is_active?: boolean
          max_coins_purchase?: number | null
          min_coins_purchase?: number
          price_per_coin: number
          promotions_enabled?: boolean
          purchases_enabled?: boolean
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          country_code?: string
          created_at?: string
          currency_code?: string
          currency_symbol?: string
          effective_from?: string
          effective_to?: string | null
          id?: string
          is_active?: boolean
          max_coins_purchase?: number | null
          min_coins_purchase?: number
          price_per_coin?: number
          promotions_enabled?: boolean
          purchases_enabled?: boolean
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "coin_currency_rates_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_event_outbox: {
        Row: {
          attempts: number
          created_at: string
          disposition: string
          event_type: string
          id: string
          last_attempt_at: string | null
          last_error: string | null
          max_attempts: number
          payload: NonNullable<Json>
          processed_at: string | null
          transaction_id: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          attempts?: number
          created_at?: string
          disposition?: string
          event_type: string
          id?: string
          last_attempt_at?: string | null
          last_error?: string | null
          max_attempts?: number
          payload?: NonNullable<Json>
          processed_at?: string | null
          transaction_id?: string | null
          user_id: string
        }
        Update: {
          attempts?: number
          created_at?: string
          disposition?: string
          event_type?: string
          id?: string
          last_attempt_at?: string | null
          last_error?: string | null
          max_attempts?: number
          payload?: NonNullable<Json>
          processed_at?: string | null
          transaction_id?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "coin_event_outbox_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_event_outbox_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_gifts: {
        Row: {
          coin_amount: number
          comment_id: string | null
          country_code: string | null
          created_at: string
          entity_id: string
          entity_type: string
          gift_context: string
          gift_lot_id: string | null
          id: string
          idempotency_key: string
          note: string | null
          recipient_transaction_id: string
          recipient_user_id: string
          reversal_reason: string | null
          reversal_transaction_id: string | null
          reversed_at: string | null
          reversed_by: string | null
          sender_transaction_id: string
          sender_user_id: string
          status: string
        }
        ComputedFields: never
        Insert: {
          coin_amount: number
          comment_id?: string | null
          country_code?: string | null
          created_at?: string
          entity_id: string
          entity_type: string
          gift_context: string
          gift_lot_id?: string | null
          id?: string
          idempotency_key: string
          note?: string | null
          recipient_transaction_id: string
          recipient_user_id: string
          reversal_reason?: string | null
          reversal_transaction_id?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          sender_transaction_id: string
          sender_user_id: string
          status?: string
        }
        Update: {
          coin_amount?: number
          comment_id?: string | null
          country_code?: string | null
          created_at?: string
          entity_id?: string
          entity_type?: string
          gift_context?: string
          gift_lot_id?: string | null
          id?: string
          idempotency_key?: string
          note?: string | null
          recipient_transaction_id?: string
          recipient_user_id?: string
          reversal_reason?: string | null
          reversal_transaction_id?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          sender_transaction_id?: string
          sender_user_id?: string
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "coin_gifts_comment_id_fkey"
            columns: ["comment_id"]
            isOneToOne: false
            referencedRelation: "listing_comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_gifts_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "coin_gifts_gift_lot_id_fkey"
            columns: ["gift_lot_id"]
            isOneToOne: false
            referencedRelation: "coin_lots"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_gifts_recipient_transaction_id_fkey"
            columns: ["recipient_transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_gifts_recipient_user_id_fkey"
            columns: ["recipient_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_gifts_reversal_transaction_id_fkey"
            columns: ["reversal_transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_gifts_reversed_by_fkey"
            columns: ["reversed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_gifts_sender_transaction_id_fkey"
            columns: ["sender_transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_gifts_sender_user_id_fkey"
            columns: ["sender_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_ledger_entries: {
        Row: {
          account_type: string
          amount: number
          created_at: string
          entry_type: string
          id: string
          transaction_id: string
          user_id: string | null
          wallet_id: string | null
        }
        ComputedFields: never
        Insert: {
          account_type: string
          amount: number
          created_at?: string
          entry_type: string
          id?: string
          transaction_id: string
          user_id?: string | null
          wallet_id?: string | null
        }
        Update: {
          account_type?: string
          amount?: number
          created_at?: string
          entry_type?: string
          id?: string
          transaction_id?: string
          user_id?: string | null
          wallet_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "coin_ledger_entries_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_ledger_entries_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_ledger_entries_wallet_id_fkey"
            columns: ["wallet_id"]
            isOneToOne: false
            referencedRelation: "wallets"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_lot_allocations: {
        Row: {
          allocation_kind: string
          coins_delta: number
          created_at: string
          id: string
          lot_id: string
          reservation_id: string | null
          transaction_id: string | null
        }
        ComputedFields: never
        Insert: {
          allocation_kind: string
          coins_delta: number
          created_at?: string
          id?: string
          lot_id: string
          reservation_id?: string | null
          transaction_id?: string | null
        }
        Update: {
          allocation_kind?: string
          coins_delta?: number
          created_at?: string
          id?: string
          lot_id?: string
          reservation_id?: string | null
          transaction_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "coin_lot_allocations_lot_id_fkey"
            columns: ["lot_id"]
            isOneToOne: false
            referencedRelation: "coin_lots"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_lot_allocations_reservation_id_fkey"
            columns: ["reservation_id"]
            isOneToOne: false
            referencedRelation: "subscription_coin_reservations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_lot_allocations_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_lots: {
        Row: {
          country_code: string | null
          created_at: string
          expires_at: string | null
          gift_id: string | null
          id: string
          is_giftable: boolean
          is_purchased: boolean
          metadata: NonNullable<Json>
          origin_type: string
          original_coins: number
          purchase_order_id: string | null
          remaining_coins: number
          reserved_coins: number
          source_transaction_id: string | null
          updated_at: string
          user_id: string
          wallet_id: string
        }
        ComputedFields: never
        Insert: {
          country_code?: string | null
          created_at?: string
          expires_at?: string | null
          gift_id?: string | null
          id?: string
          is_giftable: boolean
          is_purchased: boolean
          metadata?: NonNullable<Json>
          origin_type: string
          original_coins: number
          purchase_order_id?: string | null
          remaining_coins: number
          reserved_coins?: number
          source_transaction_id?: string | null
          updated_at?: string
          user_id: string
          wallet_id: string
        }
        Update: {
          country_code?: string | null
          created_at?: string
          expires_at?: string | null
          gift_id?: string | null
          id?: string
          is_giftable?: boolean
          is_purchased?: boolean
          metadata?: NonNullable<Json>
          origin_type?: string
          original_coins?: number
          purchase_order_id?: string | null
          remaining_coins?: number
          reserved_coins?: number
          source_transaction_id?: string | null
          updated_at?: string
          user_id?: string
          wallet_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "coin_lots_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "coin_lots_gift_id_fkey"
            columns: ["gift_id"]
            isOneToOne: false
            referencedRelation: "coin_gifts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_lots_purchase_order_id_fkey"
            columns: ["purchase_order_id"]
            isOneToOne: false
            referencedRelation: "coin_purchase_orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_lots_source_transaction_id_fkey"
            columns: ["source_transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_lots_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_lots_wallet_id_fkey"
            columns: ["wallet_id"]
            isOneToOne: false
            referencedRelation: "wallets"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_packages: {
        Row: {
          badge_text: string | null
          bonus_coins: number
          coin_amount: number
          created_at: string
          currency_code: string
          id: string
          is_active: boolean
          is_popular: boolean
          price_amount: number
          sort_order: number
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          badge_text?: string | null
          bonus_coins?: number
          coin_amount: number
          created_at?: string
          currency_code?: string
          id?: string
          is_active?: boolean
          is_popular?: boolean
          price_amount: number
          sort_order?: number
          title: string
          updated_at?: string
        }
        Update: {
          badge_text?: string | null
          bonus_coins?: number
          coin_amount?: number
          created_at?: string
          currency_code?: string
          id?: string
          is_active?: boolean
          is_popular?: boolean
          price_amount?: number
          sort_order?: number
          title?: string
          updated_at?: string
        }
        Relationships: []
      }
      coin_promotion_tiers: {
        Row: {
          banner_label: string
          click_coin_cost: number | null
          click_price_fiat: number
          country_code: string
          created_at: string
          effective_from: string
          effective_to: string | null
          id: string
          is_active: boolean
          refresh_interval_hours: number | null
          ring_key: string
          tier_code: string
          tier_label: string
          tuner_step_order: number
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          banner_label?: string
          click_coin_cost?: number | null
          click_price_fiat: number
          country_code: string
          created_at?: string
          effective_from?: string
          effective_to?: string | null
          id?: string
          is_active?: boolean
          refresh_interval_hours?: number | null
          ring_key: string
          tier_code: string
          tier_label: string
          tuner_step_order: number
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          banner_label?: string
          click_coin_cost?: number | null
          click_price_fiat?: number
          country_code?: string
          created_at?: string
          effective_from?: string
          effective_to?: string | null
          id?: string
          is_active?: boolean
          refresh_interval_hours?: number | null
          ring_key?: string
          tier_code?: string
          tier_label?: string
          tuner_step_order?: number
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "coin_promotion_tiers_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "coin_promotion_tiers_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_purchase_orders: {
        Row: {
          applied_rate_snapshot: NonNullable<Json>
          approval_source: string
          auto_approval_duration_seconds: number | null
          auto_approval_eligible_at: string | null
          auto_approval_enabled_snapshot: boolean
          auto_approval_error: string | null
          auto_approval_started_at: string | null
          bank_settlement_reference: string | null
          bank_verification_source: string | null
          bank_verified: boolean
          bank_verified_amount: number | null
          bank_verified_at: string | null
          bank_verified_by: string | null
          bank_verified_currency: string | null
          bonus_coins: number
          calculated_coins: number | null
          claimed_at: string | null
          claimed_by: string | null
          coins_purchased: number
          country_code: string | null
          created_at: string
          credit_transaction_id: string | null
          credited_at: string | null
          currency_code: string
          discrepancy_coins: number
          discrepancy_notes: string | null
          discrepancy_review_required: boolean
          discrepancy_reviewed_at: string | null
          discrepancy_reviewed_by: string | null
          discrepancy_status: string
          first_review_notes: string | null
          first_reviewed_at: string | null
          first_reviewed_by: string | null
          id: string
          idempotency_key: string
          is_custom_amount: boolean
          locked_rate_per_coin: number | null
          metadata: NonNullable<Json>
          package_id: string | null
          payment_channel: string
          payment_reference: string
          price_amount: number
          proof_media_id: string | null
          proof_submitted_at: string | null
          provider_reference: string | null
          rate_locked_until: string | null
          rejected_at: string | null
          rejected_by: string | null
          rejection_reason: string | null
          requires_second_review: boolean
          sla_1h_customer_notified_at: string | null
          sla_2h_owner_escalated_at: string | null
          sla_45m_notified_at: string | null
          status: string
          total_coins: number
          transaction_id: string | null
          uncredited_fiat_remainder: number
          updated_at: string
          user_id: string
          verification_notes: string | null
          verification_payload: Json | null
          verified_amount: number | null
          verified_at: string | null
          verified_by: string | null
          verified_currency: string | null
          wallet_id: string | null
        }
        ComputedFields: never
        Insert: {
          applied_rate_snapshot?: NonNullable<Json>
          approval_source?: string
          auto_approval_duration_seconds?: number | null
          auto_approval_eligible_at?: string | null
          auto_approval_enabled_snapshot?: boolean
          auto_approval_error?: string | null
          auto_approval_started_at?: string | null
          bank_settlement_reference?: string | null
          bank_verification_source?: string | null
          bank_verified?: boolean
          bank_verified_amount?: number | null
          bank_verified_at?: string | null
          bank_verified_by?: string | null
          bank_verified_currency?: string | null
          bonus_coins?: number
          calculated_coins?: number | null
          claimed_at?: string | null
          claimed_by?: string | null
          coins_purchased: number
          country_code?: string | null
          created_at?: string
          credit_transaction_id?: string | null
          credited_at?: string | null
          currency_code?: string
          discrepancy_coins?: number
          discrepancy_notes?: string | null
          discrepancy_review_required?: boolean
          discrepancy_reviewed_at?: string | null
          discrepancy_reviewed_by?: string | null
          discrepancy_status?: string
          first_review_notes?: string | null
          first_reviewed_at?: string | null
          first_reviewed_by?: string | null
          id?: string
          idempotency_key: string
          is_custom_amount?: boolean
          locked_rate_per_coin?: number | null
          metadata?: NonNullable<Json>
          package_id?: string | null
          payment_channel?: string
          payment_reference: string
          price_amount: number
          proof_media_id?: string | null
          proof_submitted_at?: string | null
          provider_reference?: string | null
          rate_locked_until?: string | null
          rejected_at?: string | null
          rejected_by?: string | null
          rejection_reason?: string | null
          requires_second_review?: boolean
          sla_1h_customer_notified_at?: string | null
          sla_2h_owner_escalated_at?: string | null
          sla_45m_notified_at?: string | null
          status?: string
          total_coins: number
          transaction_id?: string | null
          uncredited_fiat_remainder?: number
          updated_at?: string
          user_id: string
          verification_notes?: string | null
          verification_payload?: Json | null
          verified_amount?: number | null
          verified_at?: string | null
          verified_by?: string | null
          verified_currency?: string | null
          wallet_id?: string | null
        }
        Update: {
          applied_rate_snapshot?: NonNullable<Json>
          approval_source?: string
          auto_approval_duration_seconds?: number | null
          auto_approval_eligible_at?: string | null
          auto_approval_enabled_snapshot?: boolean
          auto_approval_error?: string | null
          auto_approval_started_at?: string | null
          bank_settlement_reference?: string | null
          bank_verification_source?: string | null
          bank_verified?: boolean
          bank_verified_amount?: number | null
          bank_verified_at?: string | null
          bank_verified_by?: string | null
          bank_verified_currency?: string | null
          bonus_coins?: number
          calculated_coins?: number | null
          claimed_at?: string | null
          claimed_by?: string | null
          coins_purchased?: number
          country_code?: string | null
          created_at?: string
          credit_transaction_id?: string | null
          credited_at?: string | null
          currency_code?: string
          discrepancy_coins?: number
          discrepancy_notes?: string | null
          discrepancy_review_required?: boolean
          discrepancy_reviewed_at?: string | null
          discrepancy_reviewed_by?: string | null
          discrepancy_status?: string
          first_review_notes?: string | null
          first_reviewed_at?: string | null
          first_reviewed_by?: string | null
          id?: string
          idempotency_key?: string
          is_custom_amount?: boolean
          locked_rate_per_coin?: number | null
          metadata?: NonNullable<Json>
          package_id?: string | null
          payment_channel?: string
          payment_reference?: string
          price_amount?: number
          proof_media_id?: string | null
          proof_submitted_at?: string | null
          provider_reference?: string | null
          rate_locked_until?: string | null
          rejected_at?: string | null
          rejected_by?: string | null
          rejection_reason?: string | null
          requires_second_review?: boolean
          sla_1h_customer_notified_at?: string | null
          sla_2h_owner_escalated_at?: string | null
          sla_45m_notified_at?: string | null
          status?: string
          total_coins?: number
          transaction_id?: string | null
          uncredited_fiat_remainder?: number
          updated_at?: string
          user_id?: string
          verification_notes?: string | null
          verification_payload?: Json | null
          verified_amount?: number | null
          verified_at?: string | null
          verified_by?: string | null
          verified_currency?: string | null
          wallet_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "coin_purchase_orders_bank_verified_by_fkey"
            columns: ["bank_verified_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_claimed_by_fkey"
            columns: ["claimed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "coin_purchase_orders_credit_transaction_id_fkey"
            columns: ["credit_transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_discrepancy_reviewed_by_fkey"
            columns: ["discrepancy_reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_first_reviewed_by_fkey"
            columns: ["first_reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_package_id_fkey"
            columns: ["package_id"]
            isOneToOne: false
            referencedRelation: "coin_packages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_proof_media_id_fkey"
            columns: ["proof_media_id"]
            isOneToOne: false
            referencedRelation: "media_assets"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_rejected_by_fkey"
            columns: ["rejected_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_verified_by_fkey"
            columns: ["verified_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_purchase_orders_wallet_id_fkey"
            columns: ["wallet_id"]
            isOneToOne: false
            referencedRelation: "wallets"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_settlement_webhook_events: {
        Row: {
          bank_settlement_reference: string | null
          created_at: string
          error_message: string | null
          event_key: string
          id: string
          order_id: string | null
          payment_reference: string | null
          processed_at: string | null
          processing_status: string
          provider: string
          raw_payload: NonNullable<Json>
          verified_amount: number | null
          verified_currency: string | null
        }
        ComputedFields: never
        Insert: {
          bank_settlement_reference?: string | null
          created_at?: string
          error_message?: string | null
          event_key: string
          id?: string
          order_id?: string | null
          payment_reference?: string | null
          processed_at?: string | null
          processing_status?: string
          provider: string
          raw_payload?: NonNullable<Json>
          verified_amount?: number | null
          verified_currency?: string | null
        }
        Update: {
          bank_settlement_reference?: string | null
          created_at?: string
          error_message?: string | null
          event_key?: string
          id?: string
          order_id?: string | null
          payment_reference?: string | null
          processed_at?: string | null
          processing_status?: string
          provider?: string
          raw_payload?: NonNullable<Json>
          verified_amount?: number | null
          verified_currency?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "coin_settlement_webhook_events_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "coin_purchase_orders"
            referencedColumns: ["id"]
          },
        ]
      }
      coin_transactions: {
        Row: {
          amount: number
          beneficiary_user_id: string | null
          created_at: string
          id: string
          idempotency_key: string
          metadata: NonNullable<Json>
          reference: string | null
          reversal_of_transaction_id: string | null
          status: string
          transaction_type: string
          user_id: string
          wallet_id: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          beneficiary_user_id?: string | null
          created_at?: string
          id?: string
          idempotency_key: string
          metadata?: NonNullable<Json>
          reference?: string | null
          reversal_of_transaction_id?: string | null
          status?: string
          transaction_type: string
          user_id: string
          wallet_id?: string | null
        }
        Update: {
          amount?: number
          beneficiary_user_id?: string | null
          created_at?: string
          id?: string
          idempotency_key?: string
          metadata?: NonNullable<Json>
          reference?: string | null
          reversal_of_transaction_id?: string | null
          status?: string
          transaction_type?: string
          user_id?: string
          wallet_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "coin_transactions_beneficiary_user_id_fkey"
            columns: ["beneficiary_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_transactions_reversal_of_transaction_id_fkey"
            columns: ["reversal_of_transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_transactions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coin_transactions_wallet_id_fkey"
            columns: ["wallet_id"]
            isOneToOne: false
            referencedRelation: "wallets"
            referencedColumns: ["id"]
          },
        ]
      }
      countries: {
        Row: {
          admin_schema: NonNullable<Json>
          aliases: string[]
          bbox: Json | null
          boundary_geojson: Json | null
          boundary_source: string | null
          boundary_source_id: string | null
          boundary_updated_at: string | null
          code: string
          continent: string | null
          currency_code: string
          default_language: string | null
          dialing_code: string | null
          is_active: boolean
          is_discovery_enabled: boolean
          iso_alpha3: string | null
          iso_numeric: string | null
          latitude: number | null
          locale_code: string
          longitude: number | null
          name: string
          phone_code: string
          region_name: string | null
          slug: string | null
          source_id: string | null
          source_name: string | null
          source_updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          admin_schema?: NonNullable<Json>
          aliases?: string[]
          bbox?: Json | null
          boundary_geojson?: Json | null
          boundary_source?: string | null
          boundary_source_id?: string | null
          boundary_updated_at?: string | null
          code: string
          continent?: string | null
          currency_code: string
          default_language?: string | null
          dialing_code?: string | null
          is_active?: boolean
          is_discovery_enabled?: boolean
          iso_alpha3?: string | null
          iso_numeric?: string | null
          latitude?: number | null
          locale_code?: string
          longitude?: number | null
          name: string
          phone_code: string
          region_name?: string | null
          slug?: string | null
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
        }
        Update: {
          admin_schema?: NonNullable<Json>
          aliases?: string[]
          bbox?: Json | null
          boundary_geojson?: Json | null
          boundary_source?: string | null
          boundary_source_id?: string | null
          boundary_updated_at?: string | null
          code?: string
          continent?: string | null
          currency_code?: string
          default_language?: string | null
          dialing_code?: string | null
          is_active?: boolean
          is_discovery_enabled?: boolean
          iso_alpha3?: string | null
          iso_numeric?: string | null
          latitude?: number | null
          locale_code?: string
          longitude?: number | null
          name?: string
          phone_code?: string
          region_name?: string | null
          slug?: string | null
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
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
        ComputedFields: never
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
        ComputedFields: never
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
          customer_response: string | null
          directory: string
          id: string
          next_follow_up_at: string | null
          note: string | null
          outcome: string
          questions_raised: string | null
          stage: string | null
          subscription_interest: string | null
          target_user_id: string
          template_key: string | null
        }
        ComputedFields: never
        Insert: {
          agent_user_id: string
          channel: string
          created_at?: string
          customer_response?: string | null
          directory: string
          id?: string
          next_follow_up_at?: string | null
          note?: string | null
          outcome: string
          questions_raised?: string | null
          stage?: string | null
          subscription_interest?: string | null
          target_user_id: string
          template_key?: string | null
        }
        Update: {
          agent_user_id?: string
          channel?: string
          created_at?: string
          customer_response?: string | null
          directory?: string
          id?: string
          next_follow_up_at?: string | null
          note?: string | null
          outcome?: string
          questions_raised?: string | null
          stage?: string | null
          subscription_interest?: string | null
          target_user_id?: string
          template_key?: string | null
        }
        Relationships: []
      }
      customer_service_escalations: {
        Row: {
          agent_user_id: string
          assigned_to: string | null
          case_number: string
          category: string
          created_at: string
          description: string
          evidence_urls: string[]
          id: string
          priority: string
          resolution_notes: string | null
          resolved_at: string | null
          resolved_by: string | null
          status: string
          target_user_id: string | null
          title: string
          transaction_reference: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          agent_user_id: string
          assigned_to?: string | null
          case_number?: string
          category: string
          created_at?: string
          description: string
          evidence_urls?: string[]
          id?: string
          priority?: string
          resolution_notes?: string | null
          resolved_at?: string | null
          resolved_by?: string | null
          status?: string
          target_user_id?: string | null
          title: string
          transaction_reference?: string | null
          updated_at?: string
        }
        Update: {
          agent_user_id?: string
          assigned_to?: string | null
          case_number?: string
          category?: string
          created_at?: string
          description?: string
          evidence_urls?: string[]
          id?: string
          priority?: string
          resolution_notes?: string | null
          resolved_at?: string | null
          resolved_by?: string | null
          status?: string
          target_user_id?: string | null
          title?: string
          transaction_reference?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_service_escalations_agent_user_id_fkey"
            columns: ["agent_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_escalations_assigned_to_fkey"
            columns: ["assigned_to"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_escalations_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_escalations_target_user_id_fkey"
            columns: ["target_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_service_feedback: {
        Row: {
          agent_user_id: string
          category: string
          created_at: string
          feedback_text: string
          id: string
          plan_objection_details: string | null
          target_user_id: string | null
        }
        ComputedFields: never
        Insert: {
          agent_user_id: string
          category: string
          created_at?: string
          feedback_text: string
          id?: string
          plan_objection_details?: string | null
          target_user_id?: string | null
        }
        Update: {
          agent_user_id?: string
          category?: string
          created_at?: string
          feedback_text?: string
          id?: string
          plan_objection_details?: string | null
          target_user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "customer_service_feedback_agent_user_id_fkey"
            columns: ["agent_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_feedback_target_user_id_fkey"
            columns: ["target_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_service_follow_ups: {
        Row: {
          agent_user_id: string
          completed_at: string | null
          created_at: string
          id: string
          notes: string | null
          outcome: string | null
          preferred_time: string | null
          reason: string
          scheduled_at: string
          stage: string
          status: string
          target_user_id: string
        }
        ComputedFields: never
        Insert: {
          agent_user_id: string
          completed_at?: string | null
          created_at?: string
          id?: string
          notes?: string | null
          outcome?: string | null
          preferred_time?: string | null
          reason: string
          scheduled_at: string
          stage?: string
          status?: string
          target_user_id: string
        }
        Update: {
          agent_user_id?: string
          completed_at?: string | null
          created_at?: string
          id?: string
          notes?: string | null
          outcome?: string | null
          preferred_time?: string | null
          reason?: string
          scheduled_at?: string
          stage?: string
          status?: string
          target_user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_service_follow_ups_agent_user_id_fkey"
            columns: ["agent_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_follow_ups_target_user_id_fkey"
            columns: ["target_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_service_inspections: {
        Row: {
          agent_user_id: string
          business_owner_id: string
          checklist_results: NonNullable<Json>
          completion_percentage: number
          created_at: string
          deficiencies: string[]
          directory: string
          has_three_products: boolean
          id: string
          notes: string | null
          outcome: string
          published_products_count: number
          qualifying_products_count: number
        }
        ComputedFields: never
        Insert: {
          agent_user_id: string
          business_owner_id: string
          checklist_results?: NonNullable<Json>
          completion_percentage?: number
          created_at?: string
          deficiencies?: string[]
          directory: string
          has_three_products?: boolean
          id?: string
          notes?: string | null
          outcome: string
          published_products_count?: number
          qualifying_products_count?: number
        }
        Update: {
          agent_user_id?: string
          business_owner_id?: string
          checklist_results?: NonNullable<Json>
          completion_percentage?: number
          created_at?: string
          deficiencies?: string[]
          directory?: string
          has_three_products?: boolean
          id?: string
          notes?: string | null
          outcome?: string
          published_products_count?: number
          qualifying_products_count?: number
        }
        Relationships: [
          {
            foreignKeyName: "customer_service_inspections_agent_user_id_fkey"
            columns: ["agent_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_inspections_business_owner_id_fkey"
            columns: ["business_owner_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_service_qc_reviews: {
        Row: {
          agent_user_id: string | null
          corrective_action_required: string | null
          created_at: string
          id: string
          inspection_id: string | null
          is_accurate_plan_info: boolean | null
          is_correct_contact: boolean | null
          is_genuine_business: boolean | null
          is_showroom_inspected: boolean | null
          is_subscription_status_correct: boolean | null
          is_three_product_rule_met: boolean | null
          rating: number | null
          review_notes: string
          reviewed_by: string
          target_user_id: string
        }
        ComputedFields: never
        Insert: {
          agent_user_id?: string | null
          corrective_action_required?: string | null
          created_at?: string
          id?: string
          inspection_id?: string | null
          is_accurate_plan_info?: boolean | null
          is_correct_contact?: boolean | null
          is_genuine_business?: boolean | null
          is_showroom_inspected?: boolean | null
          is_subscription_status_correct?: boolean | null
          is_three_product_rule_met?: boolean | null
          rating?: number | null
          review_notes: string
          reviewed_by: string
          target_user_id: string
        }
        Update: {
          agent_user_id?: string | null
          corrective_action_required?: string | null
          created_at?: string
          id?: string
          inspection_id?: string | null
          is_accurate_plan_info?: boolean | null
          is_correct_contact?: boolean | null
          is_genuine_business?: boolean | null
          is_showroom_inspected?: boolean | null
          is_subscription_status_correct?: boolean | null
          is_three_product_rule_met?: boolean | null
          rating?: number | null
          review_notes?: string
          reviewed_by?: string
          target_user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_service_qc_reviews_agent_user_id_fkey"
            columns: ["agent_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_qc_reviews_inspection_id_fkey"
            columns: ["inspection_id"]
            isOneToOne: false
            referencedRelation: "customer_service_inspections"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_qc_reviews_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_qc_reviews_target_user_id_fkey"
            columns: ["target_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_service_workflow_states: {
        Row: {
          assigned_agent_id: string | null
          business_owner_id: string
          created_at: string
          cs_status: string
          do_not_contact: boolean
          interested_plan_id: string | null
          interested_plan_name: string | null
          last_inspection_id: string | null
          next_follow_up_at: string | null
          subscription_notes: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          assigned_agent_id?: string | null
          business_owner_id: string
          created_at?: string
          cs_status?: string
          do_not_contact?: boolean
          interested_plan_id?: string | null
          interested_plan_name?: string | null
          last_inspection_id?: string | null
          next_follow_up_at?: string | null
          subscription_notes?: string | null
          updated_at?: string
        }
        Update: {
          assigned_agent_id?: string | null
          business_owner_id?: string
          created_at?: string
          cs_status?: string
          do_not_contact?: boolean
          interested_plan_id?: string | null
          interested_plan_name?: string | null
          last_inspection_id?: string | null
          next_follow_up_at?: string | null
          subscription_notes?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_service_workflow_states_assigned_agent_id_fkey"
            columns: ["assigned_agent_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_workflow_states_business_owner_id_fkey"
            columns: ["business_owner_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_service_workflow_states_last_inspection_id_fkey"
            columns: ["last_inspection_id"]
            isOneToOne: false
            referencedRelation: "customer_service_inspections"
            referencedColumns: ["id"]
          },
        ]
      }
      entitlement_transition_runs: {
        Row: {
          applied_at: string
          id: string
          initiated_by: string | null
          preview_summary: NonNullable<Json>
          reason: string
          rollback_reason: string | null
          rolled_back_at: string | null
          rolled_back_by: string | null
          snapshot_listings: NonNullable<Json>
          snapshot_sellers: NonNullable<Json>
          snapshot_services: NonNullable<Json>
          status: string
        }
        ComputedFields: never
        Insert: {
          applied_at?: string
          id?: string
          initiated_by?: string | null
          preview_summary?: NonNullable<Json>
          reason: string
          rollback_reason?: string | null
          rolled_back_at?: string | null
          rolled_back_by?: string | null
          snapshot_listings?: NonNullable<Json>
          snapshot_sellers?: NonNullable<Json>
          snapshot_services?: NonNullable<Json>
          status?: string
        }
        Update: {
          applied_at?: string
          id?: string
          initiated_by?: string | null
          preview_summary?: NonNullable<Json>
          reason?: string
          rollback_reason?: string | null
          rolled_back_at?: string | null
          rolled_back_by?: string | null
          snapshot_listings?: NonNullable<Json>
          snapshot_sellers?: NonNullable<Json>
          snapshot_services?: NonNullable<Json>
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "entitlement_transition_runs_initiated_by_fkey"
            columns: ["initiated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "entitlement_transition_runs_rolled_back_by_fkey"
            columns: ["rolled_back_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      geo_aliases: {
        Row: {
          alias_norm: string
          country_code: string
          created_at: string
          entity_id: string
          entity_type: string
          id: string
          raw_alias: string
        }
        ComputedFields: never
        Insert: {
          alias_norm: string
          country_code: string
          created_at?: string
          entity_id: string
          entity_type: string
          id?: string
          raw_alias: string
        }
        Update: {
          alias_norm?: string
          country_code?: string
          created_at?: string
          entity_id?: string
          entity_type?: string
          id?: string
          raw_alias?: string
        }
        Relationships: [
          {
            foreignKeyName: "geo_aliases_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
        ]
      }
      geo_dataset_imports: {
        Row: {
          cities_upserted: number
          countries_upserted: number
          details: NonNullable<Json>
          id: string
          imported_at: string
          regions_upserted: number
          source_name: string
          source_version: string | null
          status: string
          subregions_upserted: number
        }
        ComputedFields: never
        Insert: {
          cities_upserted?: number
          countries_upserted?: number
          details?: NonNullable<Json>
          id?: string
          imported_at?: string
          regions_upserted?: number
          source_name: string
          source_version?: string | null
          status?: string
          subregions_upserted?: number
        }
        Update: {
          cities_upserted?: number
          countries_upserted?: number
          details?: NonNullable<Json>
          id?: string
          imported_at?: string
          regions_upserted?: number
          source_name?: string
          source_version?: string | null
          status?: string
          subregions_upserted?: number
        }
        Relationships: []
      }
      geo_geocode_cache: {
        Row: {
          attribution: string
          country_code: string | null
          created_at: string
          display_name: string | null
          expires_at: string
          latitude: number | null
          location_precision: string
          longitude: number | null
          provider: string
          query_hash: string
          raw_metadata: NonNullable<Json>
          raw_query: string
        }
        ComputedFields: never
        Insert: {
          attribution: string
          country_code?: string | null
          created_at?: string
          display_name?: string | null
          expires_at?: string
          latitude?: number | null
          location_precision?: string
          longitude?: number | null
          provider: string
          query_hash: string
          raw_metadata?: NonNullable<Json>
          raw_query: string
        }
        Update: {
          attribution?: string
          country_code?: string | null
          created_at?: string
          display_name?: string | null
          expires_at?: string
          latitude?: number | null
          location_precision?: string
          longitude?: number | null
          provider?: string
          query_hash?: string
          raw_metadata?: NonNullable<Json>
          raw_query?: string
        }
        Relationships: []
      }
      geo_localities: {
        Row: {
          aliases: string[]
          bbox: Json | null
          city_id: string
          created_at: string
          id: string
          is_active: boolean
          latitude: number | null
          locality_type: string
          longitude: number | null
          name: string
          population: number | null
          slug: string | null
          source_id: string | null
          source_name: string | null
          source_updated_at: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          aliases?: string[]
          bbox?: Json | null
          city_id: string
          created_at?: string
          id?: string
          is_active?: boolean
          latitude?: number | null
          locality_type?: string
          longitude?: number | null
          name: string
          population?: number | null
          slug?: string | null
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
          updated_at?: string
        }
        Update: {
          aliases?: string[]
          bbox?: Json | null
          city_id?: string
          created_at?: string
          id?: string
          is_active?: boolean
          latitude?: number | null
          locality_type?: string
          longitude?: number | null
          name?: string
          population?: number | null
          slug?: string | null
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "geo_localities_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
        ]
      }
      geo_location_requests: {
        Row: {
          city_id: string | null
          country_code: string | null
          created_at: string
          id: string
          latitude: number | null
          longitude: number | null
          parent_location_text: string | null
          region_id: string | null
          requested_by: string
          requested_level: string
          requested_name: string
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          source_context: string
          status: string
        }
        ComputedFields: never
        Insert: {
          city_id?: string | null
          country_code?: string | null
          created_at?: string
          id?: string
          latitude?: number | null
          longitude?: number | null
          parent_location_text?: string | null
          region_id?: string | null
          requested_by: string
          requested_level: string
          requested_name: string
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          source_context?: string
          status?: string
        }
        Update: {
          city_id?: string | null
          country_code?: string | null
          created_at?: string
          id?: string
          latitude?: number | null
          longitude?: number | null
          parent_location_text?: string | null
          region_id?: string | null
          requested_by?: string
          requested_level?: string
          requested_name?: string
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          source_context?: string
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "geo_location_requests_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "geo_location_requests_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "geo_location_requests_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
        ]
      }
      geo_region_merge_audit: {
        Row: {
          country_code: string
          id: string
          loser_name: string
          loser_region_id: string
          merged_at: string
          repointed_summary: NonNullable<Json>
          winner_name: string
          winner_region_id: string
        }
        ComputedFields: never
        Insert: {
          country_code: string
          id?: string
          loser_name: string
          loser_region_id: string
          merged_at?: string
          repointed_summary?: NonNullable<Json>
          winner_name: string
          winner_region_id: string
        }
        Update: {
          country_code?: string
          id?: string
          loser_name?: string
          loser_region_id?: string
          merged_at?: string
          repointed_summary?: NonNullable<Json>
          winner_name?: string
          winner_region_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "geo_region_merge_audit_loser_region_id_fkey"
            columns: ["loser_region_id"]
            isOneToOne: true
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "geo_region_merge_audit_winner_region_id_fkey"
            columns: ["winner_region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
        ]
      }
      geo_seo_landing_stats: {
        Row: {
          canonical_path: string
          category_id: string
          category_name: string
          category_slug: string
          country_code: string
          country_name: string
          country_slug: string
          distinct_seller_count: number
          eligible_listing_count: number
          ineligible_reason: string | null
          is_indexable: boolean
          last_listing_updated_at: string | null
          location_entity_id: string | null
          location_entity_type: string | null
          location_name: string | null
          location_slug: string | null
          max_amount: number | null
          min_amount: number | null
          page_level: string
          primary_currency_code: string | null
          refreshed_at: string
          subcategory_id: string | null
          subcategory_name: string | null
          subcategory_slug: string | null
        }
        ComputedFields: never
        Insert: {
          canonical_path: string
          category_id: string
          category_name: string
          category_slug: string
          country_code: string
          country_name: string
          country_slug: string
          distinct_seller_count?: number
          eligible_listing_count?: number
          ineligible_reason?: string | null
          is_indexable?: boolean
          last_listing_updated_at?: string | null
          location_entity_id?: string | null
          location_entity_type?: string | null
          location_name?: string | null
          location_slug?: string | null
          max_amount?: number | null
          min_amount?: number | null
          page_level: string
          primary_currency_code?: string | null
          refreshed_at?: string
          subcategory_id?: string | null
          subcategory_name?: string | null
          subcategory_slug?: string | null
        }
        Update: {
          canonical_path?: string
          category_id?: string
          category_name?: string
          category_slug?: string
          country_code?: string
          country_name?: string
          country_slug?: string
          distinct_seller_count?: number
          eligible_listing_count?: number
          ineligible_reason?: string | null
          is_indexable?: boolean
          last_listing_updated_at?: string | null
          location_entity_id?: string | null
          location_entity_type?: string | null
          location_name?: string | null
          location_slug?: string | null
          max_amount?: number | null
          min_amount?: number | null
          page_level?: string
          primary_currency_code?: string | null
          refreshed_at?: string
          subcategory_id?: string | null
          subcategory_name?: string | null
          subcategory_slug?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "geo_seo_landing_stats_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "geo_seo_landing_stats_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "geo_seo_landing_stats_subcategory_id_fkey"
            columns: ["subcategory_id"]
            isOneToOne: false
            referencedRelation: "subcategories"
            referencedColumns: ["id"]
          },
        ]
      }
      geo_seo_refresh_signals: {
        Row: {
          id: number
          processed_at: string | null
          requested_at: string
        }
        ComputedFields: never
        Insert: {
          id?: number
          processed_at?: string | null
          requested_at?: string
        }
        Update: {
          id?: number
          processed_at?: string | null
          requested_at?: string
        }
        Relationships: []
      }
      geo_streets: {
        Row: {
          aliases: string[]
          city_id: string
          created_at: string
          id: string
          locality_id: string | null
          name: string
          source_id: string | null
          source_name: string | null
          source_updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          aliases?: string[]
          city_id: string
          created_at?: string
          id?: string
          locality_id?: string | null
          name: string
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
        }
        Update: {
          aliases?: string[]
          city_id?: string
          created_at?: string
          id?: string
          locality_id?: string | null
          name?: string
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "geo_streets_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "geo_streets_locality_id_fkey"
            columns: ["locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
          },
        ]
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
        ComputedFields: never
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
      listing_comment_reports: {
        Row: {
          comment_id: string
          created_at: string
          details: string | null
          id: string
          reason_category: string
          reporter_user_id: string
          resolution_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          comment_id: string
          created_at?: string
          details?: string | null
          id?: string
          reason_category: string
          reporter_user_id: string
          resolution_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
        }
        Update: {
          comment_id?: string
          created_at?: string
          details?: string | null
          id?: string
          reason_category?: string
          reporter_user_id?: string
          resolution_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "listing_comment_reports_comment_id_fkey"
            columns: ["comment_id"]
            isOneToOne: false
            referencedRelation: "listing_comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_comment_reports_reporter_user_id_fkey"
            columns: ["reporter_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_comment_reports_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      listing_comments: {
        Row: {
          author_user_id: string
          body: string
          created_at: string
          edited_at: string | null
          entity_id: string
          entity_type: string
          gift_coins_total: number
          gift_count: number
          id: string
          is_pinned: boolean
          moderated_at: string | null
          moderated_by: string | null
          moderation_reason: string | null
          parent_comment_id: string | null
          replies_count: number
          root_comment_id: string | null
          seller_id: string
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          author_user_id: string
          body: string
          created_at?: string
          edited_at?: string | null
          entity_id: string
          entity_type: string
          gift_coins_total?: number
          gift_count?: number
          id?: string
          is_pinned?: boolean
          moderated_at?: string | null
          moderated_by?: string | null
          moderation_reason?: string | null
          parent_comment_id?: string | null
          replies_count?: number
          root_comment_id?: string | null
          seller_id: string
          status?: string
          updated_at?: string
        }
        Update: {
          author_user_id?: string
          body?: string
          created_at?: string
          edited_at?: string | null
          entity_id?: string
          entity_type?: string
          gift_coins_total?: number
          gift_count?: number
          id?: string
          is_pinned?: boolean
          moderated_at?: string | null
          moderated_by?: string | null
          moderation_reason?: string | null
          parent_comment_id?: string | null
          replies_count?: number
          root_comment_id?: string | null
          seller_id?: string
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "listing_comments_author_user_id_fkey"
            columns: ["author_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_comments_moderated_by_fkey"
            columns: ["moderated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_comments_parent_comment_id_fkey"
            columns: ["parent_comment_id"]
            isOneToOne: false
            referencedRelation: "listing_comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_comments_root_comment_id_fkey"
            columns: ["root_comment_id"]
            isOneToOne: false
            referencedRelation: "listing_comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_comments_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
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
        ComputedFields: never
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
      listing_locations: {
        Row: {
          city_id: string | null
          country_code: string
          created_at: string
          id: string
          is_active: boolean
          is_primary: boolean
          latitude: number | null
          listing_id: string
          locality_id: string | null
          longitude: number | null
          region_id: string | null
          seller_location_id: string | null
        }
        ComputedFields: never
        Insert: {
          city_id?: string | null
          country_code: string
          created_at?: string
          id?: string
          is_active?: boolean
          is_primary?: boolean
          latitude?: number | null
          listing_id: string
          locality_id?: string | null
          longitude?: number | null
          region_id?: string | null
          seller_location_id?: string | null
        }
        Update: {
          city_id?: string | null
          country_code?: string
          created_at?: string
          id?: string
          is_active?: boolean
          is_primary?: boolean
          latitude?: number | null
          listing_id?: string
          locality_id?: string | null
          longitude?: number | null
          region_id?: string | null
          seller_location_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "listing_locations_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_locations_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "listing_locations_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_locations_locality_id_fkey"
            columns: ["locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_locations_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_locations_seller_location_id_fkey"
            columns: ["seller_location_id"]
            isOneToOne: false
            referencedRelation: "seller_locations"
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
        ComputedFields: never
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
      listing_promotions: {
        Row: {
          activated_at: string | null
          banner_label: string
          budget_coins: number
          click_coin_cost: number
          click_price_fiat: number
          clicks_charged_count: number
          country_code: string
          created_at: string
          exhausted_at: string | null
          id: string
          item_kind: string
          listing_id: string | null
          paused_at: string | null
          pricing_snapshot: NonNullable<Json>
          refresh_interval_hours: number
          ring_key: string
          seller_id: string
          service_id: string | null
          spent_coins: number
          status: string
          terminated_at: string | null
          tier_code: string
          tier_id: string
          tier_label: string
          tuner_step_order: number
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          activated_at?: string | null
          banner_label?: string
          budget_coins?: number
          click_coin_cost: number
          click_price_fiat: number
          clicks_charged_count?: number
          country_code: string
          created_at?: string
          exhausted_at?: string | null
          id?: string
          item_kind?: string
          listing_id?: string | null
          paused_at?: string | null
          pricing_snapshot?: NonNullable<Json>
          refresh_interval_hours: number
          ring_key: string
          seller_id: string
          service_id?: string | null
          spent_coins?: number
          status?: string
          terminated_at?: string | null
          tier_code: string
          tier_id: string
          tier_label: string
          tuner_step_order: number
          updated_at?: string
          user_id: string
        }
        Update: {
          activated_at?: string | null
          banner_label?: string
          budget_coins?: number
          click_coin_cost?: number
          click_price_fiat?: number
          clicks_charged_count?: number
          country_code?: string
          created_at?: string
          exhausted_at?: string | null
          id?: string
          item_kind?: string
          listing_id?: string | null
          paused_at?: string | null
          pricing_snapshot?: NonNullable<Json>
          refresh_interval_hours?: number
          ring_key?: string
          seller_id?: string
          service_id?: string | null
          spent_coins?: number
          status?: string
          terminated_at?: string | null
          tier_code?: string
          tier_id?: string
          tier_label?: string
          tuner_step_order?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "listing_promotions_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_promotions_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_promotions_service_id_fkey"
            columns: ["service_id"]
            isOneToOne: false
            referencedRelation: "services"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_promotions_tier_id_fkey"
            columns: ["tier_id"]
            isOneToOne: false
            referencedRelation: "coin_promotion_tiers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_promotions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      listing_refresh_events: {
        Row: {
          id: string
          interval_hours: number
          item_kind: Database["public"]["Enums"]["seller_mode"]
          listing_id: string | null
          next_refresh_at: string
          refreshed_at: string
          schedule_id: string | null
          seller_id: string
          service_id: string | null
        }
        ComputedFields: never
        Insert: {
          id?: string
          interval_hours: number
          item_kind: Database["public"]["Enums"]["seller_mode"]
          listing_id?: string | null
          next_refresh_at: string
          refreshed_at?: string
          schedule_id?: string | null
          seller_id: string
          service_id?: string | null
        }
        Update: {
          id?: string
          interval_hours?: number
          item_kind?: Database["public"]["Enums"]["seller_mode"]
          listing_id?: string | null
          next_refresh_at?: string
          refreshed_at?: string
          schedule_id?: string | null
          seller_id?: string
          service_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "listing_refresh_events_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_refresh_events_schedule_id_fkey"
            columns: ["schedule_id"]
            isOneToOne: false
            referencedRelation: "listing_refresh_schedules"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_refresh_events_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_refresh_events_service_id_fkey"
            columns: ["service_id"]
            isOneToOne: false
            referencedRelation: "services"
            referencedColumns: ["id"]
          },
        ]
      }
      listing_refresh_schedules: {
        Row: {
          created_at: string
          id: string
          interval_hours: number
          item_kind: Database["public"]["Enums"]["seller_mode"]
          last_refresh_at: string
          listing_id: string | null
          next_refresh_at: string
          pause_reason: string | null
          refresh_count: number
          refresh_status: string
          seller_id: string
          service_id: string | null
          subscription_id: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          interval_hours: number
          item_kind: Database["public"]["Enums"]["seller_mode"]
          last_refresh_at?: string
          listing_id?: string | null
          next_refresh_at: string
          pause_reason?: string | null
          refresh_count?: number
          refresh_status?: string
          seller_id: string
          service_id?: string | null
          subscription_id?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: string
          interval_hours?: number
          item_kind?: Database["public"]["Enums"]["seller_mode"]
          last_refresh_at?: string
          listing_id?: string | null
          next_refresh_at?: string
          pause_reason?: string | null
          refresh_count?: number
          refresh_status?: string
          seller_id?: string
          service_id?: string | null
          subscription_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "listing_refresh_schedules_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: true
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_refresh_schedules_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_refresh_schedules_service_id_fkey"
            columns: ["service_id"]
            isOneToOne: true
            referencedRelation: "services"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listing_refresh_schedules_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "seller_subscriptions"
            referencedColumns: ["id"]
          },
        ]
      }
      listings: {
        Row: {
          active_promotion_id: string | null
          address_line: string | null
          amount: number | null
          availability_radius_km: number | null
          catalogue_family_id: string | null
          category_id: string
          city: string | null
          created_at: string
          currency_code: string
          description: string
          family_id: string | null
          fulfilment_note: string | null
          id: string
          is_promoted: boolean
          is_starting_price: boolean
          kind: Database["public"]["Enums"]["seller_mode"]
          last_discovery_refresh_at: string | null
          latitude: number | null
          location_city_id: string | null
          location_country: string | null
          location_locality_id: string | null
          location_precision: string
          location_region_id: string | null
          longitude: number | null
          moderation_note: string | null
          origin_country: string | null
          price_ngn: number | null
          price_unit: string | null
          promotion_tier_step: number | null
          published_at: string | null
          quality_score: number
          quota_pause_reason: string | null
          quota_paused_at: string | null
          refresh_count: number
          search_text: string
          search_tsv: unknown
          seller_id: string
          seller_location_id: string | null
          ships_to: string[] | null
          slug: string
          state: string | null
          status: Database["public"]["Enums"]["listing_status"]
          subcategory_id: string | null
          title: string
          updated_at: string
          visibility_multiplier: number
          visibility_tier: string
        }
        ComputedFields: never
        Insert: {
          active_promotion_id?: string | null
          address_line?: string | null
          amount?: number | null
          availability_radius_km?: number | null
          catalogue_family_id?: string | null
          category_id: string
          city?: string | null
          created_at?: string
          currency_code?: string
          description?: string
          family_id?: string | null
          fulfilment_note?: string | null
          id?: string
          is_promoted?: boolean
          is_starting_price?: boolean
          kind?: Database["public"]["Enums"]["seller_mode"]
          last_discovery_refresh_at?: string | null
          latitude?: number | null
          location_city_id?: string | null
          location_country?: string | null
          location_locality_id?: string | null
          location_precision?: string
          location_region_id?: string | null
          longitude?: number | null
          moderation_note?: string | null
          origin_country?: string | null
          price_ngn?: number | null
          price_unit?: string | null
          promotion_tier_step?: number | null
          published_at?: string | null
          quality_score?: number
          quota_pause_reason?: string | null
          quota_paused_at?: string | null
          refresh_count?: number
          search_text?: string
          search_tsv?: unknown
          seller_id: string
          seller_location_id?: string | null
          ships_to?: string[] | null
          slug: string
          state?: string | null
          status?: Database["public"]["Enums"]["listing_status"]
          subcategory_id?: string | null
          title: string
          updated_at?: string
          visibility_multiplier?: number
          visibility_tier?: string
        }
        Update: {
          active_promotion_id?: string | null
          address_line?: string | null
          amount?: number | null
          availability_radius_km?: number | null
          catalogue_family_id?: string | null
          category_id?: string
          city?: string | null
          created_at?: string
          currency_code?: string
          description?: string
          family_id?: string | null
          fulfilment_note?: string | null
          id?: string
          is_promoted?: boolean
          is_starting_price?: boolean
          kind?: Database["public"]["Enums"]["seller_mode"]
          last_discovery_refresh_at?: string | null
          latitude?: number | null
          location_city_id?: string | null
          location_country?: string | null
          location_locality_id?: string | null
          location_precision?: string
          location_region_id?: string | null
          longitude?: number | null
          moderation_note?: string | null
          origin_country?: string | null
          price_ngn?: number | null
          price_unit?: string | null
          promotion_tier_step?: number | null
          published_at?: string | null
          quality_score?: number
          quota_pause_reason?: string | null
          quota_paused_at?: string | null
          refresh_count?: number
          search_text?: string
          search_tsv?: unknown
          seller_id?: string
          seller_location_id?: string | null
          ships_to?: string[] | null
          slug?: string
          state?: string | null
          status?: Database["public"]["Enums"]["listing_status"]
          subcategory_id?: string | null
          title?: string
          updated_at?: string
          visibility_multiplier?: number
          visibility_tier?: string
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
            foreignKeyName: "listings_location_locality_id_fkey"
            columns: ["location_locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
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
            foreignKeyName: "listings_seller_location_id_fkey"
            columns: ["seller_location_id"]
            isOneToOne: false
            referencedRelation: "seller_locations"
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
      marketer_audit_logs: {
        Row: {
          action: string
          actor_role: string
          actor_user_id: string | null
          created_at: string
          details: NonNullable<Json>
          entity_id: string | null
          entity_type: string
          id: string
          marketer_id: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_role?: string
          actor_user_id?: string | null
          created_at?: string
          details?: NonNullable<Json>
          entity_id?: string | null
          entity_type: string
          id?: string
          marketer_id?: string | null
        }
        Update: {
          action?: string
          actor_role?: string
          actor_user_id?: string | null
          created_at?: string
          details?: NonNullable<Json>
          entity_id?: string | null
          entity_type?: string
          id?: string
          marketer_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "marketer_audit_logs_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_business_attributions: {
        Row: {
          acquisition_code_used: string | null
          assigned_by: string | null
          attributed_at: string
          attribution_source: string
          attribution_state: string
          contract_id: string | null
          created_at: string
          id: string
          locked_at: string
          marketer_id: string
          notes: string | null
          owner_user_id: string
          reassigned_from_marketer_id: string | null
          seller_id: string
          separate_referrer_user_id: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          acquisition_code_used?: string | null
          assigned_by?: string | null
          attributed_at?: string
          attribution_source?: string
          attribution_state?: string
          contract_id?: string | null
          created_at?: string
          id?: string
          locked_at?: string
          marketer_id: string
          notes?: string | null
          owner_user_id: string
          reassigned_from_marketer_id?: string | null
          seller_id: string
          separate_referrer_user_id?: string | null
          updated_at?: string
        }
        Update: {
          acquisition_code_used?: string | null
          assigned_by?: string | null
          attributed_at?: string
          attribution_source?: string
          attribution_state?: string
          contract_id?: string | null
          created_at?: string
          id?: string
          locked_at?: string
          marketer_id?: string
          notes?: string | null
          owner_user_id?: string
          reassigned_from_marketer_id?: string | null
          seller_id?: string
          separate_referrer_user_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "marketer_business_attributions_contract_id_fkey"
            columns: ["contract_id"]
            isOneToOne: false
            referencedRelation: "marketer_contracts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_business_attributions_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_business_attributions_reassigned_from_marketer_id_fkey"
            columns: ["reassigned_from_marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_business_attributions_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: true
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_compensation_rules: {
        Row: {
          amount: number | null
          contract_id: string
          created_at: string
          currency_code: string
          id: string
          is_enabled: boolean
          marketer_id: string
          milestone_type: string
          notes: string | null
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          amount?: number | null
          contract_id: string
          created_at?: string
          currency_code?: string
          id?: string
          is_enabled?: boolean
          marketer_id: string
          milestone_type: string
          notes?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          amount?: number | null
          contract_id?: string
          created_at?: string
          currency_code?: string
          id?: string
          is_enabled?: boolean
          marketer_id?: string
          milestone_type?: string
          notes?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "marketer_compensation_rules_contract_id_fkey"
            columns: ["contract_id"]
            isOneToOne: false
            referencedRelation: "marketer_contracts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_compensation_rules_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "marketer_compensation_rules_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_contracts: {
        Row: {
          created_at: string
          created_by: string | null
          currency_code: string
          end_reason: string | null
          ended_at: string | null
          ends_at: string
          id: string
          marketer_id: string
          notes: string | null
          period_number: number
          renewed_from_contract_id: string | null
          starts_at: string
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          currency_code?: string
          end_reason?: string | null
          ended_at?: string | null
          ends_at: string
          id?: string
          marketer_id: string
          notes?: string | null
          period_number: number
          renewed_from_contract_id?: string | null
          starts_at?: string
          status?: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          currency_code?: string
          end_reason?: string | null
          ended_at?: string | null
          ends_at?: string
          id?: string
          marketer_id?: string
          notes?: string | null
          period_number?: number
          renewed_from_contract_id?: string | null
          starts_at?: string
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "marketer_contracts_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "marketer_contracts_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_contracts_renewed_from_contract_id_fkey"
            columns: ["renewed_from_contract_id"]
            isOneToOne: false
            referencedRelation: "marketer_contracts"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_crm_notes: {
        Row: {
          author_role: string
          author_user_id: string
          business_attribution_id: string
          created_at: string
          id: string
          marketer_id: string
          note: string
          visibility: string
        }
        ComputedFields: never
        Insert: {
          author_role: string
          author_user_id: string
          business_attribution_id: string
          created_at?: string
          id?: string
          marketer_id: string
          note: string
          visibility?: string
        }
        Update: {
          author_role?: string
          author_user_id?: string
          business_attribution_id?: string
          created_at?: string
          id?: string
          marketer_id?: string
          note?: string
          visibility?: string
        }
        Relationships: [
          {
            foreignKeyName: "marketer_crm_notes_business_attribution_id_fkey"
            columns: ["business_attribution_id"]
            isOneToOne: false
            referencedRelation: "marketer_business_attributions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_crm_notes_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_earnings: {
        Row: {
          amount: number
          approved_at: string | null
          approved_by: string | null
          available_at: string | null
          business_attribution_id: string
          contract_id: string | null
          created_at: string
          currency_code: string
          evidence_snapshot: NonNullable<Json>
          id: string
          idempotency_key: string
          marketer_id: string
          milestone_id: string
          milestone_type: string
          paid_at: string | null
          payment_request_id: string | null
          rejection_reason: string | null
          reversal_reason: string | null
          rule_id: string | null
          rule_snapshot: NonNullable<Json>
          seller_id: string
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          approved_at?: string | null
          approved_by?: string | null
          available_at?: string | null
          business_attribution_id: string
          contract_id?: string | null
          created_at?: string
          currency_code: string
          evidence_snapshot?: NonNullable<Json>
          id?: string
          idempotency_key: string
          marketer_id: string
          milestone_id: string
          milestone_type: string
          paid_at?: string | null
          payment_request_id?: string | null
          rejection_reason?: string | null
          reversal_reason?: string | null
          rule_id?: string | null
          rule_snapshot?: NonNullable<Json>
          seller_id: string
          status?: string
          updated_at?: string
        }
        Update: {
          amount?: number
          approved_at?: string | null
          approved_by?: string | null
          available_at?: string | null
          business_attribution_id?: string
          contract_id?: string | null
          created_at?: string
          currency_code?: string
          evidence_snapshot?: NonNullable<Json>
          id?: string
          idempotency_key?: string
          marketer_id?: string
          milestone_id?: string
          milestone_type?: string
          paid_at?: string | null
          payment_request_id?: string | null
          rejection_reason?: string | null
          reversal_reason?: string | null
          rule_id?: string | null
          rule_snapshot?: NonNullable<Json>
          seller_id?: string
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "marketer_earnings_business_attribution_id_fkey"
            columns: ["business_attribution_id"]
            isOneToOne: false
            referencedRelation: "marketer_business_attributions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_earnings_contract_id_fkey"
            columns: ["contract_id"]
            isOneToOne: false
            referencedRelation: "marketer_contracts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_earnings_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "marketer_earnings_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_earnings_milestone_id_fkey"
            columns: ["milestone_id"]
            isOneToOne: true
            referencedRelation: "marketer_milestones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_earnings_payment_request_fk"
            columns: ["payment_request_id"]
            isOneToOne: false
            referencedRelation: "marketer_payment_requests"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_earnings_rule_id_fkey"
            columns: ["rule_id"]
            isOneToOne: false
            referencedRelation: "marketer_compensation_rules"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_earnings_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_fraud_flags: {
        Row: {
          business_attribution_id: string | null
          created_at: string
          evidence: NonNullable<Json>
          flag_type: string
          id: string
          idempotency_key: string | null
          marketer_id: string | null
          resolution_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          seller_id: string | null
          severity: string
          status: string
          updated_at: string
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          business_attribution_id?: string | null
          created_at?: string
          evidence?: NonNullable<Json>
          flag_type: string
          id?: string
          idempotency_key?: string | null
          marketer_id?: string | null
          resolution_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          seller_id?: string | null
          severity?: string
          status?: string
          updated_at?: string
          user_id?: string | null
        }
        Update: {
          business_attribution_id?: string | null
          created_at?: string
          evidence?: NonNullable<Json>
          flag_type?: string
          id?: string
          idempotency_key?: string | null
          marketer_id?: string | null
          resolution_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          seller_id?: string | null
          severity?: string
          status?: string
          updated_at?: string
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "marketer_fraud_flags_business_attribution_id_fkey"
            columns: ["business_attribution_id"]
            isOneToOne: false
            referencedRelation: "marketer_business_attributions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_fraud_flags_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_fraud_flags_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_link_visits: {
        Row: {
          acquisition_code: string
          created_at: string
          id: string
          landing_path: string | null
          marketer_id: string
          visitor_session_key: string | null
        }
        ComputedFields: never
        Insert: {
          acquisition_code: string
          created_at?: string
          id?: string
          landing_path?: string | null
          marketer_id: string
          visitor_session_key?: string | null
        }
        Update: {
          acquisition_code?: string
          created_at?: string
          id?: string
          landing_path?: string | null
          marketer_id?: string
          visitor_session_key?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "marketer_link_visits_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_milestones: {
        Row: {
          achieved_at: string | null
          business_attribution_id: string
          contract_id: string | null
          created_at: string
          evidence: NonNullable<Json>
          id: string
          idempotency_key: string | null
          marketer_id: string
          milestone_type: string
          progress_count: number
          review_note: string | null
          seller_id: string
          source_entity_id: string | null
          source_entity_type: string | null
          status: string
          threshold_count: number
          updated_at: string
          verified_at: string | null
          verified_by: string | null
        }
        ComputedFields: never
        Insert: {
          achieved_at?: string | null
          business_attribution_id: string
          contract_id?: string | null
          created_at?: string
          evidence?: NonNullable<Json>
          id?: string
          idempotency_key?: string | null
          marketer_id: string
          milestone_type: string
          progress_count?: number
          review_note?: string | null
          seller_id: string
          source_entity_id?: string | null
          source_entity_type?: string | null
          status?: string
          threshold_count?: number
          updated_at?: string
          verified_at?: string | null
          verified_by?: string | null
        }
        Update: {
          achieved_at?: string | null
          business_attribution_id?: string
          contract_id?: string | null
          created_at?: string
          evidence?: NonNullable<Json>
          id?: string
          idempotency_key?: string | null
          marketer_id?: string
          milestone_type?: string
          progress_count?: number
          review_note?: string | null
          seller_id?: string
          source_entity_id?: string | null
          source_entity_type?: string | null
          status?: string
          threshold_count?: number
          updated_at?: string
          verified_at?: string | null
          verified_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "marketer_milestones_business_attribution_id_fkey"
            columns: ["business_attribution_id"]
            isOneToOne: false
            referencedRelation: "marketer_business_attributions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_milestones_contract_id_fkey"
            columns: ["contract_id"]
            isOneToOne: false
            referencedRelation: "marketer_contracts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_milestones_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_milestones_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_payment_requests: {
        Row: {
          admin_note: string | null
          amount: number
          contract_id: string | null
          created_at: string
          currency_code: string
          earning_ids: string[]
          id: string
          marketer_id: string
          marketer_note: string | null
          paid_at: string | null
          payout_destination_snapshot: NonNullable<Json>
          reviewed_at: string | null
          reviewed_by: string | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          admin_note?: string | null
          amount: number
          contract_id?: string | null
          created_at?: string
          currency_code: string
          earning_ids: string[]
          id?: string
          marketer_id: string
          marketer_note?: string | null
          paid_at?: string | null
          payout_destination_snapshot?: NonNullable<Json>
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          updated_at?: string
        }
        Update: {
          admin_note?: string | null
          amount?: number
          contract_id?: string | null
          created_at?: string
          currency_code?: string
          earning_ids?: string[]
          id?: string
          marketer_id?: string
          marketer_note?: string | null
          paid_at?: string | null
          payout_destination_snapshot?: NonNullable<Json>
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "marketer_payment_requests_contract_id_fkey"
            columns: ["contract_id"]
            isOneToOne: false
            referencedRelation: "marketer_contracts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_payment_requests_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "marketer_payment_requests_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_payouts: {
        Row: {
          amount: number
          created_at: string
          currency_code: string
          id: string
          marketer_id: string
          note: string | null
          paid_at: string
          paid_by: string
          payment_method: string
          payment_reference: string
          payment_request_id: string
          payout_destination_snapshot: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          currency_code: string
          id?: string
          marketer_id: string
          note?: string | null
          paid_at?: string
          paid_by: string
          payment_method: string
          payment_reference: string
          payment_request_id: string
          payout_destination_snapshot?: NonNullable<Json>
        }
        Update: {
          amount?: number
          created_at?: string
          currency_code?: string
          id?: string
          marketer_id?: string
          note?: string | null
          paid_at?: string
          paid_by?: string
          payment_method?: string
          payment_reference?: string
          payment_request_id?: string
          payout_destination_snapshot?: NonNullable<Json>
        }
        Relationships: [
          {
            foreignKeyName: "marketer_payouts_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "marketer_payouts_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_payouts_payment_request_id_fkey"
            columns: ["payment_request_id"]
            isOneToOne: true
            referencedRelation: "marketer_payment_requests"
            referencedColumns: ["id"]
          },
        ]
      }
      marketer_profiles: {
        Row: {
          acquisition_code: string
          activated_at: string | null
          assigned_at: string
          assigned_by: string | null
          created_at: string
          id: string
          notes: string | null
          payout_account_name: string | null
          payout_account_number: string | null
          payout_bank_name: string | null
          payout_details_json: NonNullable<Json>
          payout_method: string | null
          preferred_currency: string
          status: string
          suspended_at: string | null
          suspension_reason: string | null
          terminated_at: string | null
          termination_reason: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          acquisition_code: string
          activated_at?: string | null
          assigned_at?: string
          assigned_by?: string | null
          created_at?: string
          id?: string
          notes?: string | null
          payout_account_name?: string | null
          payout_account_number?: string | null
          payout_bank_name?: string | null
          payout_details_json?: NonNullable<Json>
          payout_method?: string | null
          preferred_currency?: string
          status?: string
          suspended_at?: string | null
          suspension_reason?: string | null
          terminated_at?: string | null
          termination_reason?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          acquisition_code?: string
          activated_at?: string | null
          assigned_at?: string
          assigned_by?: string | null
          created_at?: string
          id?: string
          notes?: string | null
          payout_account_name?: string | null
          payout_account_number?: string | null
          payout_bank_name?: string | null
          payout_details_json?: NonNullable<Json>
          payout_method?: string | null
          preferred_currency?: string
          status?: string
          suspended_at?: string | null
          suspension_reason?: string | null
          terminated_at?: string | null
          termination_reason?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "marketer_profiles_preferred_currency_fkey"
            columns: ["preferred_currency"]
            isOneToOne: false
            referencedRelation: "currencies"
            referencedColumns: ["code"]
          },
        ]
      }
      marketer_user_attributions: {
        Row: {
          acquisition_code_used: string
          blocked_reason: string | null
          captured_at: string
          contract_id: string | null
          converted_at: string | null
          created_at: string
          device_signal_hash: string | null
          id: string
          marketer_id: string
          network_signal_hash: string | null
          separate_referrer_user_id: string | null
          source: string
          state: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          acquisition_code_used: string
          blocked_reason?: string | null
          captured_at?: string
          contract_id?: string | null
          converted_at?: string | null
          created_at?: string
          device_signal_hash?: string | null
          id?: string
          marketer_id: string
          network_signal_hash?: string | null
          separate_referrer_user_id?: string | null
          source?: string
          state?: string
          updated_at?: string
          user_id: string
        }
        Update: {
          acquisition_code_used?: string
          blocked_reason?: string | null
          captured_at?: string
          contract_id?: string | null
          converted_at?: string | null
          created_at?: string
          device_signal_hash?: string | null
          id?: string
          marketer_id?: string
          network_signal_hash?: string | null
          separate_referrer_user_id?: string | null
          source?: string
          state?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "marketer_user_attributions_contract_id_fkey"
            columns: ["contract_id"]
            isOneToOne: false
            referencedRelation: "marketer_contracts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marketer_user_attributions_marketer_id_fkey"
            columns: ["marketer_id"]
            isOneToOne: false
            referencedRelation: "marketer_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      marketplace_events: {
        Row: {
          created_at: string
          entity_id: string | null
          entity_type: string
          event_type: string
          id: string
          metadata: NonNullable<Json>
          rank_position: number | null
          referrer_source: string | null
          search_event_id: string | null
          seller_id: string | null
          session_id: string
          source_component: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          entity_id?: string | null
          entity_type: string
          event_type: string
          id?: string
          metadata?: NonNullable<Json>
          rank_position?: number | null
          referrer_source?: string | null
          search_event_id?: string | null
          seller_id?: string | null
          session_id: string
          source_component?: string | null
          user_id?: string | null
        }
        Update: {
          created_at?: string
          entity_id?: string | null
          entity_type?: string
          event_type?: string
          id?: string
          metadata?: NonNullable<Json>
          rank_position?: number | null
          referrer_source?: string | null
          search_event_id?: string | null
          seller_id?: string | null
          session_id?: string
          source_component?: string | null
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "marketplace_events_search_event_id_fkey"
            columns: ["search_event_id"]
            isOneToOne: false
            referencedRelation: "search_events"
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
          owner_user_id: string | null
          provider: string
          resource_type: string | null
          seller_id: string | null
          size_bytes: number | null
          storage_path: string
          updated_at: string
          width: number | null
        }
        ComputedFields: never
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
          owner_user_id?: string | null
          provider?: string
          resource_type?: string | null
          seller_id?: string | null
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
          owner_user_id?: string | null
          provider?: string
          resource_type?: string | null
          seller_id?: string | null
          size_bytes?: number | null
          storage_path?: string
          updated_at?: string
          width?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "media_assets_owner_user_id_fkey"
            columns: ["owner_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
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
        ComputedFields: never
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
      notification_delivery_logs: {
        Row: {
          attempt_count: number
          category: string
          created_at: string
          http_status: number | null
          id: string
          metadata: NonNullable<Json>
          notification_id: string | null
          notification_type: string
          reason: string | null
          status: string
          subscription_id: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          attempt_count?: number
          category: string
          created_at?: string
          http_status?: number | null
          id?: string
          metadata?: NonNullable<Json>
          notification_id?: string | null
          notification_type: string
          reason?: string | null
          status: string
          subscription_id?: string | null
          user_id?: string | null
        }
        Update: {
          attempt_count?: number
          category?: string
          created_at?: string
          http_status?: number | null
          id?: string
          metadata?: NonNullable<Json>
          notification_id?: string | null
          notification_type?: string
          reason?: string | null
          status?: string
          subscription_id?: string | null
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "notification_delivery_logs_notification_id_fkey"
            columns: ["notification_id"]
            isOneToOne: false
            referencedRelation: "notifications"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_delivery_logs_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "push_subscriptions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_delivery_logs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      notification_preferences: {
        Row: {
          business_enquiries_enabled: boolean
          comments_enabled: boolean
          created_at: string
          gifts_enabled: boolean
          interested_category_ids: string[]
          interested_niche_ids: string[]
          marketing_enabled: boolean
          orders_enabled: boolean
          preferred_city: string | null
          preferred_city_id: string | null
          preferred_country: string | null
          preferred_locality_id: string | null
          preferred_region: string | null
          preferred_region_id: string | null
          push_enabled: boolean
          referral_updates_enabled: boolean
          replies_enabled: boolean
          subscription_updates_enabled: boolean
          system_alerts_enabled: boolean
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          business_enquiries_enabled?: boolean
          comments_enabled?: boolean
          created_at?: string
          gifts_enabled?: boolean
          interested_category_ids?: string[]
          interested_niche_ids?: string[]
          marketing_enabled?: boolean
          orders_enabled?: boolean
          preferred_city?: string | null
          preferred_city_id?: string | null
          preferred_country?: string | null
          preferred_locality_id?: string | null
          preferred_region?: string | null
          preferred_region_id?: string | null
          push_enabled?: boolean
          referral_updates_enabled?: boolean
          replies_enabled?: boolean
          subscription_updates_enabled?: boolean
          system_alerts_enabled?: boolean
          updated_at?: string
          user_id: string
        }
        Update: {
          business_enquiries_enabled?: boolean
          comments_enabled?: boolean
          created_at?: string
          gifts_enabled?: boolean
          interested_category_ids?: string[]
          interested_niche_ids?: string[]
          marketing_enabled?: boolean
          orders_enabled?: boolean
          preferred_city?: string | null
          preferred_city_id?: string | null
          preferred_country?: string | null
          preferred_locality_id?: string | null
          preferred_region?: string | null
          preferred_region_id?: string | null
          push_enabled?: boolean
          referral_updates_enabled?: boolean
          replies_enabled?: boolean
          subscription_updates_enabled?: boolean
          system_alerts_enabled?: boolean
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "notification_preferences_preferred_city_id_fkey"
            columns: ["preferred_city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_preferences_preferred_locality_id_fkey"
            columns: ["preferred_locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_preferences_preferred_region_id_fkey"
            columns: ["preferred_region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_preferences_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      notifications: {
        Row: {
          action_url: string | null
          actor_id: string | null
          body: string
          category: string
          comment_id: string | null
          created_at: string
          entity_id: string | null
          entity_type: string | null
          id: string
          idempotency_key: string | null
          is_mandatory: boolean
          listing_id: string | null
          listing_type: string | null
          metadata: NonNullable<Json>
          read_at: string | null
          source_id: string | null
          source_type: string | null
          title: string
          type: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          action_url?: string | null
          actor_id?: string | null
          body?: string
          category?: string
          comment_id?: string | null
          created_at?: string
          entity_id?: string | null
          entity_type?: string | null
          id?: string
          idempotency_key?: string | null
          is_mandatory?: boolean
          listing_id?: string | null
          listing_type?: string | null
          metadata?: NonNullable<Json>
          read_at?: string | null
          source_id?: string | null
          source_type?: string | null
          title: string
          type: string
          user_id: string
        }
        Update: {
          action_url?: string | null
          actor_id?: string | null
          body?: string
          category?: string
          comment_id?: string | null
          created_at?: string
          entity_id?: string | null
          entity_type?: string | null
          id?: string
          idempotency_key?: string | null
          is_mandatory?: boolean
          listing_id?: string | null
          listing_type?: string | null
          metadata?: NonNullable<Json>
          read_at?: string | null
          source_id?: string | null
          source_type?: string | null
          title?: string
          type?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "notifications_actor_id_fkey"
            columns: ["actor_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      payment_submissions: {
        Row: {
          account_id: string | null
          activated_at: string | null
          amount: number
          approval_source: string
          auto_activate_at: string
          auto_approval_duration_seconds: number | null
          auto_approval_eligible_at: string | null
          coin_reservation_id: string | null
          created_at: string
          currency_code: string
          id: string
          plan_id: string
          processing_completed_at: string | null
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
        ComputedFields: never
        Insert: {
          account_id?: string | null
          activated_at?: string | null
          amount: number
          approval_source?: string
          auto_activate_at?: string
          auto_approval_duration_seconds?: number | null
          auto_approval_eligible_at?: string | null
          coin_reservation_id?: string | null
          created_at?: string
          currency_code: string
          id?: string
          plan_id: string
          processing_completed_at?: string | null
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
          approval_source?: string
          auto_activate_at?: string
          auto_approval_duration_seconds?: number | null
          auto_approval_eligible_at?: string | null
          coin_reservation_id?: string | null
          created_at?: string
          currency_code?: string
          id?: string
          plan_id?: string
          processing_completed_at?: string | null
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
            foreignKeyName: "payment_submissions_coin_reservation_id_fkey"
            columns: ["coin_reservation_id"]
            isOneToOne: false
            referencedRelation: "subscription_coin_reservations"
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
        ComputedFields: never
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
          features: NonNullable<Json>
          icon_key: string
          id: string
          is_active: boolean
          is_default: boolean
          is_promo_active: boolean
          name: string
          price_ngn_monthly: number
          promo_amount_monthly: number | null
          promo_ring_key: string | null
          sort_order: number
          target_mode: Database["public"]["Enums"]["seller_mode"]
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount_monthly?: number | null
          benefits?: string[]
          code: string
          country_code?: string | null
          created_at?: string
          currency_code?: string
          description?: string | null
          features?: NonNullable<Json>
          icon_key?: string
          id?: string
          is_active?: boolean
          is_default?: boolean
          is_promo_active?: boolean
          name: string
          price_ngn_monthly?: number
          promo_amount_monthly?: number | null
          promo_ring_key?: string | null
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
          features?: NonNullable<Json>
          icon_key?: string
          id?: string
          is_active?: boolean
          is_default?: boolean
          is_promo_active?: boolean
          name?: string
          price_ngn_monthly?: number
          promo_amount_monthly?: number | null
          promo_ring_key?: string | null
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
        ComputedFields: never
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
          customer_service_display_name: string | null
          display_name: string | null
          id: string
          locale: string
          phone: string | null
          timezone: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_service_display_name?: string | null
          display_name?: string | null
          id: string
          locale?: string
          phone?: string | null
          timezone?: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          customer_service_display_name?: string | null
          display_name?: string | null
          id?: string
          locale?: string
          phone?: string | null
          timezone?: string
          updated_at?: string
        }
        Relationships: []
      }
      promotion_click_events: {
        Row: {
          account_promotion_id: string | null
          actor_user_id: string | null
          click_coin_cost: number
          click_kind: string
          coin_transaction_id: string | null
          coins_charged: number
          created_at: string
          id: string
          idempotency_key: string | null
          item_kind: string
          listing_id: string | null
          metadata: NonNullable<Json>
          promotion_id: string | null
          seller_id: string
          service_id: string | null
          session_id: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          account_promotion_id?: string | null
          actor_user_id?: string | null
          click_coin_cost?: number
          click_kind?: string
          coin_transaction_id?: string | null
          coins_charged?: number
          created_at?: string
          id?: string
          idempotency_key?: string | null
          item_kind?: string
          listing_id?: string | null
          metadata?: NonNullable<Json>
          promotion_id?: string | null
          seller_id: string
          service_id?: string | null
          session_id?: string | null
          status: string
        }
        Update: {
          account_promotion_id?: string | null
          actor_user_id?: string | null
          click_coin_cost?: number
          click_kind?: string
          coin_transaction_id?: string | null
          coins_charged?: number
          created_at?: string
          id?: string
          idempotency_key?: string | null
          item_kind?: string
          listing_id?: string | null
          metadata?: NonNullable<Json>
          promotion_id?: string | null
          seller_id?: string
          service_id?: string | null
          session_id?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "promotion_click_events_account_promotion_id_fkey"
            columns: ["account_promotion_id"]
            isOneToOne: false
            referencedRelation: "seller_account_promotions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "promotion_click_events_actor_user_id_fkey"
            columns: ["actor_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "promotion_click_events_coin_transaction_id_fkey"
            columns: ["coin_transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "promotion_click_events_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "promotion_click_events_promotion_id_fkey"
            columns: ["promotion_id"]
            isOneToOne: false
            referencedRelation: "listing_promotions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "promotion_click_events_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "promotion_click_events_service_id_fkey"
            columns: ["service_id"]
            isOneToOne: false
            referencedRelation: "services"
            referencedColumns: ["id"]
          },
        ]
      }
      push_campaign_recipients: {
        Row: {
          attempts: number
          available_at: string
          campaign_id: string
          created_at: string
          id: string
          last_error: string | null
          locked_at: string | null
          sent_at: string | null
          status: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          attempts?: number
          available_at?: string
          campaign_id: string
          created_at?: string
          id?: string
          last_error?: string | null
          locked_at?: string | null
          sent_at?: string | null
          status?: string
          user_id: string
        }
        Update: {
          attempts?: number
          available_at?: string
          campaign_id?: string
          created_at?: string
          id?: string
          last_error?: string | null
          locked_at?: string | null
          sent_at?: string | null
          status?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "push_campaign_recipients_campaign_id_fkey"
            columns: ["campaign_id"]
            isOneToOne: false
            referencedRelation: "push_campaigns"
            referencedColumns: ["id"]
          },
        ]
      }
      push_campaigns: {
        Row: {
          account_type: string | null
          audience_estimate: number | null
          audience_filter: NonNullable<Json>
          body: string
          category_id: string | null
          city: string | null
          completed_at: string | null
          confirmed_at: string | null
          country_code: string | null
          created_at: string
          created_by: string
          created_day: string
          destination_url: string
          id: string
          image_url: string | null
          niche_id: string | null
          region: string | null
          status: string
          target_city_id: string | null
          target_latitude: number | null
          target_locality_id: string | null
          target_longitude: number | null
          target_radius_km: number | null
          target_region_id: string | null
          title: string
        }
        ComputedFields: never
        Insert: {
          account_type?: string | null
          audience_estimate?: number | null
          audience_filter?: NonNullable<Json>
          body: string
          category_id?: string | null
          city?: string | null
          completed_at?: string | null
          confirmed_at?: string | null
          country_code?: string | null
          created_at?: string
          created_by: string
          created_day?: string
          destination_url: string
          id?: string
          image_url?: string | null
          niche_id?: string | null
          region?: string | null
          status?: string
          target_city_id?: string | null
          target_latitude?: number | null
          target_locality_id?: string | null
          target_longitude?: number | null
          target_radius_km?: number | null
          target_region_id?: string | null
          title: string
        }
        Update: {
          account_type?: string | null
          audience_estimate?: number | null
          audience_filter?: NonNullable<Json>
          body?: string
          category_id?: string | null
          city?: string | null
          completed_at?: string | null
          confirmed_at?: string | null
          country_code?: string | null
          created_at?: string
          created_by?: string
          created_day?: string
          destination_url?: string
          id?: string
          image_url?: string | null
          niche_id?: string | null
          region?: string | null
          status?: string
          target_city_id?: string | null
          target_latitude?: number | null
          target_locality_id?: string | null
          target_longitude?: number | null
          target_radius_km?: number | null
          target_region_id?: string | null
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "push_campaigns_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "push_campaigns_target_city_id_fkey"
            columns: ["target_city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "push_campaigns_target_locality_id_fkey"
            columns: ["target_locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "push_campaigns_target_region_id_fkey"
            columns: ["target_region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
        ]
      }
      push_client_diagnostics: {
        Row: {
          created_at: string
          detail: string | null
          event: string
          id: number
          ip_hash: string | null
          notification_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          detail?: string | null
          event: string
          id?: never
          ip_hash?: string | null
          notification_id?: string | null
        }
        Update: {
          created_at?: string
          detail?: string | null
          event?: string
          id?: never
          ip_hash?: string | null
          notification_id?: string | null
        }
        Relationships: []
      }
      push_dispatch_outbox: {
        Row: {
          attempts: number
          available_at: string
          created_at: string
          id: string
          last_error: string | null
          locked_at: string | null
          notification_id: string
          status: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          attempts?: number
          available_at?: string
          created_at?: string
          id?: string
          last_error?: string | null
          locked_at?: string | null
          notification_id: string
          status?: string
          updated_at?: string
          user_id: string
        }
        Update: {
          attempts?: number
          available_at?: string
          created_at?: string
          id?: string
          last_error?: string | null
          locked_at?: string | null
          notification_id?: string
          status?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "push_dispatch_outbox_notification_id_fkey"
            columns: ["notification_id"]
            isOneToOne: true
            referencedRelation: "notifications"
            referencedColumns: ["id"]
          },
        ]
      }
      push_subscriptions: {
        Row: {
          auth: string
          browser: string | null
          created_at: string
          device_label: string | null
          endpoint: string
          failure_count: number
          id: string
          is_active: boolean
          last_failure_at: string | null
          last_seen_at: string
          last_success_at: string | null
          p256dh: string
          platform: string | null
          updated_at: string
          user_agent: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          auth: string
          browser?: string | null
          created_at?: string
          device_label?: string | null
          endpoint: string
          failure_count?: number
          id?: string
          is_active?: boolean
          last_failure_at?: string | null
          last_seen_at?: string
          last_success_at?: string | null
          p256dh: string
          platform?: string | null
          updated_at?: string
          user_agent?: string | null
          user_id: string
        }
        Update: {
          auth?: string
          browser?: string | null
          created_at?: string
          device_label?: string | null
          endpoint?: string
          failure_count?: number
          id?: string
          is_active?: boolean
          last_failure_at?: string | null
          last_seen_at?: string
          last_success_at?: string | null
          p256dh?: string
          platform?: string | null
          updated_at?: string
          user_agent?: string | null
          user_id?: string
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
        ComputedFields: never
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
      referral_attributions: {
        Row: {
          attributed_at: string
          attribution_method: string
          attribution_state: string
          created_at: string
          device_signal_hash: string | null
          id: string
          locked_at: string
          metadata: NonNullable<Json>
          network_signal_hash: string | null
          referral_code_id: string
          referral_code_used: string
          referred_user_id: string
          referrer_user_id: string
          registered_at: string
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          risk_classification: string
          risk_reasons: NonNullable<Json>
          risk_score: number
          updated_at: string
          verification_status: string
        }
        ComputedFields: never
        Insert: {
          attributed_at?: string
          attribution_method?: string
          attribution_state?: string
          created_at?: string
          device_signal_hash?: string | null
          id?: string
          locked_at?: string
          metadata?: NonNullable<Json>
          network_signal_hash?: string | null
          referral_code_id: string
          referral_code_used: string
          referred_user_id: string
          referrer_user_id: string
          registered_at?: string
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          risk_classification?: string
          risk_reasons?: NonNullable<Json>
          risk_score?: number
          updated_at?: string
          verification_status?: string
        }
        Update: {
          attributed_at?: string
          attribution_method?: string
          attribution_state?: string
          created_at?: string
          device_signal_hash?: string | null
          id?: string
          locked_at?: string
          metadata?: NonNullable<Json>
          network_signal_hash?: string | null
          referral_code_id?: string
          referral_code_used?: string
          referred_user_id?: string
          referrer_user_id?: string
          registered_at?: string
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          risk_classification?: string
          risk_reasons?: NonNullable<Json>
          risk_score?: number
          updated_at?: string
          verification_status?: string
        }
        Relationships: [
          {
            foreignKeyName: "referral_attributions_referral_code_id_fkey"
            columns: ["referral_code_id"]
            isOneToOne: false
            referencedRelation: "referral_codes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_attributions_referred_user_id_fkey"
            columns: ["referred_user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_attributions_referrer_user_id_fkey"
            columns: ["referrer_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_attributions_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      referral_audit_logs: {
        Row: {
          action: string
          actor_id: string | null
          created_at: string
          id: string
          new_data: Json | null
          previous_data: Json | null
          reason: string
          target_id: string
          target_type: string
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id?: string | null
          created_at?: string
          id?: string
          new_data?: Json | null
          previous_data?: Json | null
          reason: string
          target_id: string
          target_type: string
        }
        Update: {
          action?: string
          actor_id?: string | null
          created_at?: string
          id?: string
          new_data?: Json | null
          previous_data?: Json | null
          reason?: string
          target_id?: string
          target_type?: string
        }
        Relationships: [
          {
            foreignKeyName: "referral_audit_logs_actor_id_fkey"
            columns: ["actor_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      referral_codes: {
        Row: {
          code: string
          created_at: string
          id: string
          is_active: boolean
          metadata: NonNullable<Json>
          status: string
          suspended_at: string | null
          suspended_by: string | null
          suspension_reason: string | null
          updated_at: string
          user_id: string
          visit_count: number
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          id?: string
          is_active?: boolean
          metadata?: NonNullable<Json>
          status?: string
          suspended_at?: string | null
          suspended_by?: string | null
          suspension_reason?: string | null
          updated_at?: string
          user_id: string
          visit_count?: number
        }
        Update: {
          code?: string
          created_at?: string
          id?: string
          is_active?: boolean
          metadata?: NonNullable<Json>
          status?: string
          suspended_at?: string | null
          suspended_by?: string | null
          suspension_reason?: string | null
          updated_at?: string
          user_id?: string
          visit_count?: number
        }
        Relationships: [
          {
            foreignKeyName: "referral_codes_suspended_by_fkey"
            columns: ["suspended_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_codes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      referral_link_visits: {
        Row: {
          created_at: string
          device_signal_hash: string | null
          id: string
          landing_path: string
          referral_code: string
          referral_code_id: string
          session_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          device_signal_hash?: string | null
          id?: string
          landing_path?: string
          referral_code: string
          referral_code_id: string
          session_id: string
        }
        Update: {
          created_at?: string
          device_signal_hash?: string | null
          id?: string
          landing_path?: string
          referral_code?: string
          referral_code_id?: string
          session_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "referral_link_visits_referral_code_id_fkey"
            columns: ["referral_code_id"]
            isOneToOne: false
            referencedRelation: "referral_codes"
            referencedColumns: ["id"]
          },
        ]
      }
      referral_milestones: {
        Row: {
          attribution_id: string | null
          completed_at: string | null
          created_at: string
          evaluated_at: string
          evidence: NonNullable<Json>
          id: string
          milestone_key: string
          progress_count: number
          qualifying_entity_id: string | null
          referred_user_id: string
          seller_id: string | null
          status: string
          threshold_count: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          attribution_id?: string | null
          completed_at?: string | null
          created_at?: string
          evaluated_at?: string
          evidence?: NonNullable<Json>
          id?: string
          milestone_key: string
          progress_count?: number
          qualifying_entity_id?: string | null
          referred_user_id: string
          seller_id?: string | null
          status?: string
          threshold_count?: number
          updated_at?: string
        }
        Update: {
          attribution_id?: string | null
          completed_at?: string | null
          created_at?: string
          evaluated_at?: string
          evidence?: NonNullable<Json>
          id?: string
          milestone_key?: string
          progress_count?: number
          qualifying_entity_id?: string | null
          referred_user_id?: string
          seller_id?: string | null
          status?: string
          threshold_count?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "referral_milestones_attribution_id_fkey"
            columns: ["attribution_id"]
            isOneToOne: false
            referencedRelation: "referral_attributions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_milestones_referred_user_id_fkey"
            columns: ["referred_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_milestones_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      referral_reward_rules: {
        Row: {
          admin_notes: string | null
          auto_hold_on_risk: boolean
          config_version: number
          created_at: string
          description: string | null
          effective_from: string
          effective_to: string | null
          first_paid_subscription_only: boolean
          id: string
          is_enabled: boolean
          milestone_key: string
          min_subscription_amount: number
          name: string
          product_threshold: number
          recipient_role: string
          requires_manual_review: boolean
          reward_coins: number
          rule_key: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          admin_notes?: string | null
          auto_hold_on_risk?: boolean
          config_version?: number
          created_at?: string
          description?: string | null
          effective_from?: string
          effective_to?: string | null
          first_paid_subscription_only?: boolean
          id?: string
          is_enabled?: boolean
          milestone_key: string
          min_subscription_amount?: number
          name: string
          product_threshold?: number
          recipient_role: string
          requires_manual_review?: boolean
          reward_coins?: number
          rule_key: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          admin_notes?: string | null
          auto_hold_on_risk?: boolean
          config_version?: number
          created_at?: string
          description?: string | null
          effective_from?: string
          effective_to?: string | null
          first_paid_subscription_only?: boolean
          id?: string
          is_enabled?: boolean
          milestone_key?: string
          min_subscription_amount?: number
          name?: string
          product_threshold?: number
          recipient_role?: string
          requires_manual_review?: boolean
          reward_coins?: number
          rule_key?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "referral_reward_rules_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      referral_rewards: {
        Row: {
          attribution_id: string | null
          coin_amount: number
          created_at: string
          id: string
          idempotency_key: string
          is_legacy_frozen: boolean
          last_error: string | null
          metadata: NonNullable<Json>
          milestone_id: string
          milestone_key: string
          recipient_role: string
          recipient_user_id: string
          referred_user_id: string
          reversal_reason: string | null
          reversal_transaction_id: string | null
          reversed_at: string | null
          reversed_by: string | null
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          rule_id: string | null
          rule_key_snapshot: string
          rule_snapshot: NonNullable<Json>
          rule_version_snapshot: number
          settled_at: string | null
          status: string
          updated_at: string
          wallet_transaction_id: string | null
        }
        ComputedFields: never
        Insert: {
          attribution_id?: string | null
          coin_amount: number
          created_at?: string
          id?: string
          idempotency_key: string
          is_legacy_frozen?: boolean
          last_error?: string | null
          metadata?: NonNullable<Json>
          milestone_id: string
          milestone_key: string
          recipient_role: string
          recipient_user_id: string
          referred_user_id: string
          reversal_reason?: string | null
          reversal_transaction_id?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          rule_id?: string | null
          rule_key_snapshot: string
          rule_snapshot?: NonNullable<Json>
          rule_version_snapshot?: number
          settled_at?: string | null
          status?: string
          updated_at?: string
          wallet_transaction_id?: string | null
        }
        Update: {
          attribution_id?: string | null
          coin_amount?: number
          created_at?: string
          id?: string
          idempotency_key?: string
          is_legacy_frozen?: boolean
          last_error?: string | null
          metadata?: NonNullable<Json>
          milestone_id?: string
          milestone_key?: string
          recipient_role?: string
          recipient_user_id?: string
          referred_user_id?: string
          reversal_reason?: string | null
          reversal_transaction_id?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          rule_id?: string | null
          rule_key_snapshot?: string
          rule_snapshot?: NonNullable<Json>
          rule_version_snapshot?: number
          settled_at?: string | null
          status?: string
          updated_at?: string
          wallet_transaction_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "referral_rewards_attribution_id_fkey"
            columns: ["attribution_id"]
            isOneToOne: false
            referencedRelation: "referral_attributions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_rewards_milestone_id_fkey"
            columns: ["milestone_id"]
            isOneToOne: false
            referencedRelation: "referral_milestones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_rewards_recipient_user_id_fkey"
            columns: ["recipient_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_rewards_referred_user_id_fkey"
            columns: ["referred_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_rewards_reversal_transaction_id_fkey"
            columns: ["reversal_transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_rewards_reversed_by_fkey"
            columns: ["reversed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_rewards_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_rewards_rule_id_fkey"
            columns: ["rule_id"]
            isOneToOne: false
            referencedRelation: "referral_reward_rules"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referral_rewards_wallet_transaction_id_fkey"
            columns: ["wallet_transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
        ]
      }
      regions: {
        Row: {
          admin_label: string
          admin_level: number
          aliases: string[]
          bbox: Json | null
          canonical_region_id: string | null
          code: string
          country_code: string
          id: string
          is_active: boolean
          latitude: number | null
          longitude: number | null
          name: string
          slug: string | null
          source_id: string | null
          source_name: string | null
          source_updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          admin_label?: string
          admin_level?: number
          aliases?: string[]
          bbox?: Json | null
          canonical_region_id?: string | null
          code: string
          country_code: string
          id?: string
          is_active?: boolean
          latitude?: number | null
          longitude?: number | null
          name: string
          slug?: string | null
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
        }
        Update: {
          admin_label?: string
          admin_level?: number
          aliases?: string[]
          bbox?: Json | null
          canonical_region_id?: string | null
          code?: string
          country_code?: string
          id?: string
          is_active?: boolean
          latitude?: number | null
          longitude?: number | null
          name?: string
          slug?: string | null
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "regions_canonical_region_id_fkey"
            columns: ["canonical_region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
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
        ComputedFields: never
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
      search_events: {
        Row: {
          created_at: string
          detected_intent: string
          duration_ms: number
          id: string
          query_normalized: string
          query_raw: string
          results_count: number
          section_tab: string
          selected_id: string | null
          selected_type: string | null
          user_city: string | null
          user_country: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          detected_intent: string
          duration_ms: number
          id?: string
          query_normalized: string
          query_raw: string
          results_count?: number
          section_tab?: string
          selected_id?: string | null
          selected_type?: string | null
          user_city?: string | null
          user_country?: string | null
        }
        Update: {
          created_at?: string
          detected_intent?: string
          duration_ms?: number
          id?: string
          query_normalized?: string
          query_raw?: string
          results_count?: number
          section_tab?: string
          selected_id?: string | null
          selected_type?: string | null
          user_city?: string | null
          user_country?: string | null
        }
        Relationships: []
      }
      search_synonyms: {
        Row: {
          created_at: string
          expansions: string[]
          id: string
          term: string
        }
        ComputedFields: never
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
      seller_account_promotions: {
        Row: {
          activated_at: string | null
          banner_label: string
          budget_coins: number
          click_coin_cost: number
          click_price_fiat: number
          clicks_charged_count: number
          country_code: string
          created_at: string
          icon_key: string | null
          id: string
          last_saved_at: string | null
          pause_reason: string | null
          paused_at: string | null
          pricing_snapshot: NonNullable<Json>
          refresh_interval_hours: number
          ring_key: string
          seller_id: string
          spent_coins: number
          status: string
          tier_code: string
          tier_id: string
          tier_label: string
          tuner_step_order: number
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          activated_at?: string | null
          banner_label?: string
          budget_coins?: number
          click_coin_cost: number
          click_price_fiat: number
          clicks_charged_count?: number
          country_code: string
          created_at?: string
          icon_key?: string | null
          id?: string
          last_saved_at?: string | null
          pause_reason?: string | null
          paused_at?: string | null
          pricing_snapshot?: NonNullable<Json>
          refresh_interval_hours: number
          ring_key: string
          seller_id: string
          spent_coins?: number
          status?: string
          tier_code: string
          tier_id: string
          tier_label: string
          tuner_step_order: number
          updated_at?: string
          user_id: string
        }
        Update: {
          activated_at?: string | null
          banner_label?: string
          budget_coins?: number
          click_coin_cost?: number
          click_price_fiat?: number
          clicks_charged_count?: number
          country_code?: string
          created_at?: string
          icon_key?: string | null
          id?: string
          last_saved_at?: string | null
          pause_reason?: string | null
          paused_at?: string | null
          pricing_snapshot?: NonNullable<Json>
          refresh_interval_hours?: number
          ring_key?: string
          seller_id?: string
          spent_coins?: number
          status?: string
          tier_code?: string
          tier_id?: string
          tier_label?: string
          tuner_step_order?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "seller_account_promotions_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: true
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seller_account_promotions_tier_id_fkey"
            columns: ["tier_id"]
            isOneToOne: false
            referencedRelation: "coin_promotion_tiers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seller_account_promotions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      seller_follows: {
        Row: {
          created_at: string
          seller_id: string
          user_id: string
        }
        ComputedFields: never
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
      seller_locations: {
        Row: {
          address_line: string | null
          city_id: string | null
          country_code: string
          created_at: string
          id: string
          is_active: boolean
          is_default: boolean
          is_public: boolean
          label: string
          latitude: number | null
          locality_id: string | null
          location_precision: string
          longitude: number | null
          region_id: string | null
          seller_id: string
          street_id: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          address_line?: string | null
          city_id?: string | null
          country_code: string
          created_at?: string
          id?: string
          is_active?: boolean
          is_default?: boolean
          is_public?: boolean
          label?: string
          latitude?: number | null
          locality_id?: string | null
          location_precision?: string
          longitude?: number | null
          region_id?: string | null
          seller_id: string
          street_id?: string | null
          updated_at?: string
        }
        Update: {
          address_line?: string | null
          city_id?: string | null
          country_code?: string
          created_at?: string
          id?: string
          is_active?: boolean
          is_default?: boolean
          is_public?: boolean
          label?: string
          latitude?: number | null
          locality_id?: string | null
          location_precision?: string
          longitude?: number | null
          region_id?: string | null
          seller_id?: string
          street_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "seller_locations_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seller_locations_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "seller_locations_locality_id_fkey"
            columns: ["locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seller_locations_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seller_locations_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seller_locations_street_id_fkey"
            columns: ["street_id"]
            isOneToOne: false
            referencedRelation: "geo_streets"
            referencedColumns: ["id"]
          },
        ]
      }
      seller_subscriptions: {
        Row: {
          cancel_at_period_end: boolean
          cancelled_at: string | null
          cancelled_by: string | null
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
        ComputedFields: never
        Insert: {
          cancel_at_period_end?: boolean
          cancelled_at?: string | null
          cancelled_by?: string | null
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
          cancel_at_period_end?: boolean
          cancelled_at?: string | null
          cancelled_by?: string | null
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
          call_phone_e164: string | null
          city_id: string | null
          country_code: string
          created_at: string
          default_location_id: string | null
          entitlement_transitioned_at: string | null
          free_active_listing_id: string | null
          free_active_service_id: string | null
          id: string
          is_verified: boolean
          keep_showroom_active: boolean
          keep_showroom_active_plan_id: string | null
          keep_showroom_active_reason: string | null
          keep_showroom_active_standard_duration_days: number | null
          keep_showroom_active_standard_price: number | null
          keep_showroom_active_until: string | null
          keep_showroom_active_updated_at: string | null
          keep_showroom_active_updated_by: string | null
          manual_refresh_enabled: boolean | null
          mode: Database["public"]["Enums"]["seller_mode"]
          niche_id: string
          owner_id: string
          plan_id: string | null
          refresh_interval_override_hours: number | null
          refresh_policy_reason: string | null
          refresh_policy_updated_at: string | null
          refresh_policy_updated_by: string | null
          region_id: string | null
          status: Database["public"]["Enums"]["seller_status"]
          updated_at: string
          visibility_mode: string
          whatsapp_e164: string
        }
        ComputedFields: never
        Insert: {
          call_phone_e164?: string | null
          city_id?: string | null
          country_code?: string
          created_at?: string
          default_location_id?: string | null
          entitlement_transitioned_at?: string | null
          free_active_listing_id?: string | null
          free_active_service_id?: string | null
          id?: string
          is_verified?: boolean
          keep_showroom_active?: boolean
          keep_showroom_active_plan_id?: string | null
          keep_showroom_active_reason?: string | null
          keep_showroom_active_standard_duration_days?: number | null
          keep_showroom_active_standard_price?: number | null
          keep_showroom_active_until?: string | null
          keep_showroom_active_updated_at?: string | null
          keep_showroom_active_updated_by?: string | null
          manual_refresh_enabled?: boolean | null
          mode: Database["public"]["Enums"]["seller_mode"]
          niche_id: string
          owner_id: string
          plan_id?: string | null
          refresh_interval_override_hours?: number | null
          refresh_policy_reason?: string | null
          refresh_policy_updated_at?: string | null
          refresh_policy_updated_by?: string | null
          region_id?: string | null
          status?: Database["public"]["Enums"]["seller_status"]
          updated_at?: string
          visibility_mode?: string
          whatsapp_e164: string
        }
        Update: {
          call_phone_e164?: string | null
          city_id?: string | null
          country_code?: string
          created_at?: string
          default_location_id?: string | null
          entitlement_transitioned_at?: string | null
          free_active_listing_id?: string | null
          free_active_service_id?: string | null
          id?: string
          is_verified?: boolean
          keep_showroom_active?: boolean
          keep_showroom_active_plan_id?: string | null
          keep_showroom_active_reason?: string | null
          keep_showroom_active_standard_duration_days?: number | null
          keep_showroom_active_standard_price?: number | null
          keep_showroom_active_until?: string | null
          keep_showroom_active_updated_at?: string | null
          keep_showroom_active_updated_by?: string | null
          manual_refresh_enabled?: boolean | null
          mode?: Database["public"]["Enums"]["seller_mode"]
          niche_id?: string
          owner_id?: string
          plan_id?: string | null
          refresh_interval_override_hours?: number | null
          refresh_policy_reason?: string | null
          refresh_policy_updated_at?: string | null
          refresh_policy_updated_by?: string | null
          region_id?: string | null
          status?: Database["public"]["Enums"]["seller_status"]
          updated_at?: string
          visibility_mode?: string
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
            foreignKeyName: "sellers_default_location_fk"
            columns: ["default_location_id"]
            isOneToOne: false
            referencedRelation: "seller_locations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sellers_free_active_listing_id_fkey"
            columns: ["free_active_listing_id"]
            isOneToOne: false
            referencedRelation: "listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sellers_free_active_service_id_fkey"
            columns: ["free_active_service_id"]
            isOneToOne: false
            referencedRelation: "services"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sellers_keep_showroom_active_plan_id_fkey"
            columns: ["keep_showroom_active_plan_id"]
            isOneToOne: false
            referencedRelation: "plans"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sellers_keep_showroom_active_updated_by_fkey"
            columns: ["keep_showroom_active_updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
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
      seo_discovery_outbox: {
        Row: {
          attempts: number
          canonical_url: string
          created_at: string
          dedupe_bucket: number
          entity_id: string | null
          entity_type: string
          event_type: string
          id: string
          last_error: string | null
          next_attempt_at: string
          status: string
          submitted_at: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          attempts?: number
          canonical_url: string
          created_at?: string
          dedupe_bucket?: number
          entity_id?: string | null
          entity_type: string
          event_type: string
          id?: string
          last_error?: string | null
          next_attempt_at?: string
          status?: string
          submitted_at?: string | null
          updated_at?: string
        }
        Update: {
          attempts?: number
          canonical_url?: string
          created_at?: string
          dedupe_bucket?: number
          entity_id?: string | null
          entity_type?: string
          event_type?: string
          id?: string
          last_error?: string | null
          next_attempt_at?: string
          status?: string
          submitted_at?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      seo_discovery_run_log: {
        Row: {
          claimed_count: number
          completed_at: string | null
          created_at: string
          duration_ms: number | null
          error_message: string | null
          failed_count: number
          http_status: number | null
          id: string
          run_source: string
          skipped_count: number
          started_at: string
          submitted_count: number
        }
        ComputedFields: never
        Insert: {
          claimed_count?: number
          completed_at?: string | null
          created_at?: string
          duration_ms?: number | null
          error_message?: string | null
          failed_count?: number
          http_status?: number | null
          id?: string
          run_source: string
          skipped_count?: number
          started_at?: string
          submitted_count?: number
        }
        Update: {
          claimed_count?: number
          completed_at?: string | null
          created_at?: string
          duration_ms?: number | null
          error_message?: string | null
          failed_count?: number
          http_status?: number | null
          id?: string
          run_source?: string
          skipped_count?: number
          started_at?: string
          submitted_count?: number
        }
        Relationships: []
      }
      seo_reconciliation_runs: {
        Row: {
          active_products: number
          active_services: number
          alerts: NonNullable<Json>
          created_at: string
          eligible_showrooms: number
          empty_or_ineligible_showrooms: number
          expired_subscriptions_processed: number
          id: string
          indexable_location_pages: number
          ledger_summary: NonNullable<Json>
          notes: NonNullable<Json>
          outbox_failed: number
          outbox_pending: number
          outbox_skipped: number
          outbox_submitted: number
          paused_quota_products: number
          paused_quota_services: number
          redirect_registry_count: number
          run_source: string
        }
        ComputedFields: never
        Insert: {
          active_products?: number
          active_services?: number
          alerts?: NonNullable<Json>
          created_at?: string
          eligible_showrooms?: number
          empty_or_ineligible_showrooms?: number
          expired_subscriptions_processed?: number
          id?: string
          indexable_location_pages?: number
          ledger_summary?: NonNullable<Json>
          notes?: NonNullable<Json>
          outbox_failed?: number
          outbox_pending?: number
          outbox_skipped?: number
          outbox_submitted?: number
          paused_quota_products?: number
          paused_quota_services?: number
          redirect_registry_count?: number
          run_source?: string
        }
        Update: {
          active_products?: number
          active_services?: number
          alerts?: NonNullable<Json>
          created_at?: string
          eligible_showrooms?: number
          empty_or_ineligible_showrooms?: number
          expired_subscriptions_processed?: number
          id?: string
          indexable_location_pages?: number
          ledger_summary?: NonNullable<Json>
          notes?: NonNullable<Json>
          outbox_failed?: number
          outbox_pending?: number
          outbox_skipped?: number
          outbox_submitted?: number
          paused_quota_products?: number
          paused_quota_services?: number
          redirect_registry_count?: number
          run_source?: string
        }
        Relationships: []
      }
      seo_url_discovery_ledger: {
        Row: {
          bing_crawl_state: string | null
          bing_discovery_date: string | null
          bing_inspected_at: string | null
          bing_is_page: boolean | null
          bing_last_crawled_at: string | null
          canonical_url: string
          entity_id: string | null
          entity_type: string
          excluded_reason: string | null
          gsc_coverage_state: string | null
          gsc_inspected_at: string | null
          gsc_last_crawled_at: string | null
          gsc_verdict: string | null
          is_currently_eligible: boolean
          last_entity_updated_at: string | null
          last_indexnow_error: string | null
          last_indexnow_http_status: number | null
          last_indexnow_submitted_at: string | null
          outbox_last_event_at: string | null
          outbox_status: string | null
          sitemap_partition: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          bing_crawl_state?: string | null
          bing_discovery_date?: string | null
          bing_inspected_at?: string | null
          bing_is_page?: boolean | null
          bing_last_crawled_at?: string | null
          canonical_url: string
          entity_id?: string | null
          entity_type: string
          excluded_reason?: string | null
          gsc_coverage_state?: string | null
          gsc_inspected_at?: string | null
          gsc_last_crawled_at?: string | null
          gsc_verdict?: string | null
          is_currently_eligible?: boolean
          last_entity_updated_at?: string | null
          last_indexnow_error?: string | null
          last_indexnow_http_status?: number | null
          last_indexnow_submitted_at?: string | null
          outbox_last_event_at?: string | null
          outbox_status?: string | null
          sitemap_partition: string
          updated_at?: string
        }
        Update: {
          bing_crawl_state?: string | null
          bing_discovery_date?: string | null
          bing_inspected_at?: string | null
          bing_is_page?: boolean | null
          bing_last_crawled_at?: string | null
          canonical_url?: string
          entity_id?: string | null
          entity_type?: string
          excluded_reason?: string | null
          gsc_coverage_state?: string | null
          gsc_inspected_at?: string | null
          gsc_last_crawled_at?: string | null
          gsc_verdict?: string | null
          is_currently_eligible?: boolean
          last_entity_updated_at?: string | null
          last_indexnow_error?: string | null
          last_indexnow_http_status?: number | null
          last_indexnow_submitted_at?: string | null
          outbox_last_event_at?: string | null
          outbox_status?: string | null
          sitemap_partition?: string
          updated_at?: string
        }
        Relationships: []
      }
      seo_url_redirects: {
        Row: {
          category_slug: string | null
          created_at: string
          entity_id: string
          entity_title: string | null
          entity_type: string
          http_status: number
          id: string
          old_path: string
          reason: string
          seller_slug: string | null
          subcategory_slug: string | null
          target_path: string | null
          updated_at: string
          was_indexed: boolean
          was_published: boolean
        }
        ComputedFields: never
        Insert: {
          category_slug?: string | null
          created_at?: string
          entity_id: string
          entity_title?: string | null
          entity_type: string
          http_status: number
          id?: string
          old_path: string
          reason: string
          seller_slug?: string | null
          subcategory_slug?: string | null
          target_path?: string | null
          updated_at?: string
          was_indexed?: boolean
          was_published?: boolean
        }
        Update: {
          category_slug?: string | null
          created_at?: string
          entity_id?: string
          entity_title?: string | null
          entity_type?: string
          http_status?: number
          id?: string
          old_path?: string
          reason?: string
          seller_slug?: string | null
          subcategory_slug?: string | null
          target_path?: string | null
          updated_at?: string
          was_indexed?: boolean
          was_published?: boolean
        }
        Relationships: []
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
        ComputedFields: never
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
      service_locations: {
        Row: {
          city_id: string | null
          country_code: string | null
          created_at: string
          id: string
          latitude: number | null
          locality_id: string | null
          longitude: number | null
          radius_km: number | null
          region_id: string | null
          seller_location_id: string | null
          service_id: string
        }
        ComputedFields: never
        Insert: {
          city_id?: string | null
          country_code?: string | null
          created_at?: string
          id?: string
          latitude?: number | null
          locality_id?: string | null
          longitude?: number | null
          radius_km?: number | null
          region_id?: string | null
          seller_location_id?: string | null
          service_id: string
        }
        Update: {
          city_id?: string | null
          country_code?: string | null
          created_at?: string
          id?: string
          latitude?: number | null
          locality_id?: string | null
          longitude?: number | null
          radius_km?: number | null
          region_id?: string | null
          seller_location_id?: string | null
          service_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "service_locations_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "service_locations_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "service_locations_locality_id_fkey"
            columns: ["locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "service_locations_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "service_locations_seller_location_id_fkey"
            columns: ["seller_location_id"]
            isOneToOne: false
            referencedRelation: "seller_locations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "service_locations_service_id_fkey"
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
        ComputedFields: never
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
        ComputedFields: never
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
          active_promotion_id: string | null
          amount: number | null
          availability_radius_km: number | null
          category_id: string
          city: string | null
          city_id: string | null
          country_code: string | null
          created_at: string
          currency_code: string
          description: string
          id: string
          is_promoted: boolean
          is_starting_price: boolean
          last_discovery_refresh_at: string | null
          latitude: number | null
          locality_id: string | null
          location_mode: string
          location_precision: string
          longitude: number | null
          moderation_note: string | null
          price: number | null
          price_unit: string | null
          promotion_tier_step: number | null
          published_at: string | null
          quality_score: number
          quota_pause_reason: string | null
          quota_paused_at: string | null
          refresh_count: number
          region_id: string | null
          search_text: string
          search_tsv: unknown
          seller_id: string
          seller_location_id: string | null
          slug: string
          state: string | null
          status: Database["public"]["Enums"]["listing_status"]
          subcategory_id: string | null
          title: string
          updated_at: string
          visibility_multiplier: number
          visibility_tier: string
        }
        ComputedFields: never
        Insert: {
          active_promotion_id?: string | null
          amount?: number | null
          availability_radius_km?: number | null
          category_id: string
          city?: string | null
          city_id?: string | null
          country_code?: string | null
          created_at?: string
          currency_code?: string
          description?: string
          id?: string
          is_promoted?: boolean
          is_starting_price?: boolean
          last_discovery_refresh_at?: string | null
          latitude?: number | null
          locality_id?: string | null
          location_mode?: string
          location_precision?: string
          longitude?: number | null
          moderation_note?: string | null
          price?: number | null
          price_unit?: string | null
          promotion_tier_step?: number | null
          published_at?: string | null
          quality_score?: number
          quota_pause_reason?: string | null
          quota_paused_at?: string | null
          refresh_count?: number
          region_id?: string | null
          search_text?: string
          search_tsv?: unknown
          seller_id: string
          seller_location_id?: string | null
          slug: string
          state?: string | null
          status?: Database["public"]["Enums"]["listing_status"]
          subcategory_id?: string | null
          title: string
          updated_at?: string
          visibility_multiplier?: number
          visibility_tier?: string
        }
        Update: {
          active_promotion_id?: string | null
          amount?: number | null
          availability_radius_km?: number | null
          category_id?: string
          city?: string | null
          city_id?: string | null
          country_code?: string | null
          created_at?: string
          currency_code?: string
          description?: string
          id?: string
          is_promoted?: boolean
          is_starting_price?: boolean
          last_discovery_refresh_at?: string | null
          latitude?: number | null
          locality_id?: string | null
          location_mode?: string
          location_precision?: string
          longitude?: number | null
          moderation_note?: string | null
          price?: number | null
          price_unit?: string | null
          promotion_tier_step?: number | null
          published_at?: string | null
          quality_score?: number
          quota_pause_reason?: string | null
          quota_paused_at?: string | null
          refresh_count?: number
          region_id?: string | null
          search_text?: string
          search_tsv?: unknown
          seller_id?: string
          seller_location_id?: string | null
          slug?: string
          state?: string | null
          status?: Database["public"]["Enums"]["listing_status"]
          subcategory_id?: string | null
          title?: string
          updated_at?: string
          visibility_multiplier?: number
          visibility_tier?: string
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
            foreignKeyName: "services_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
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
            foreignKeyName: "services_locality_id_fkey"
            columns: ["locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "services_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "services_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "services_seller_location_id_fkey"
            columns: ["seller_location_id"]
            isOneToOne: false
            referencedRelation: "seller_locations"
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
      social_moderation_audit_logs: {
        Row: {
          action: string
          actor_id: string
          created_at: string
          id: string
          new_data: Json | null
          previous_data: Json | null
          reason: string
          target_id: string
          target_type: string
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id: string
          created_at?: string
          id?: string
          new_data?: Json | null
          previous_data?: Json | null
          reason: string
          target_id: string
          target_type: string
        }
        Update: {
          action?: string
          actor_id?: string
          created_at?: string
          id?: string
          new_data?: Json | null
          previous_data?: Json | null
          reason?: string
          target_id?: string
          target_type?: string
        }
        Relationships: [
          {
            foreignKeyName: "social_moderation_audit_logs_actor_id_fkey"
            columns: ["actor_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      staff_role_grants: {
        Row: {
          created_at: string
          granted_by: string | null
          id: string
          is_active: boolean
          reason: string | null
          revoked_at: string | null
          role: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          granted_by?: string | null
          id?: string
          is_active?: boolean
          reason?: string | null
          revoked_at?: string | null
          role: string
          user_id: string
        }
        Update: {
          created_at?: string
          granted_by?: string | null
          id?: string
          is_active?: boolean
          reason?: string | null
          revoked_at?: string | null
          role?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "staff_role_grants_granted_by_fkey"
            columns: ["granted_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "staff_role_grants_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      storefront_slug_redirects: {
        Row: {
          created_at: string
          old_slug: string
          seller_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          old_slug: string
          seller_id: string
        }
        Update: {
          created_at?: string
          old_slug?: string
          seller_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "storefront_slug_redirects_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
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
          latitude: number | null
          location_precision: string
          logo_path: string | null
          longitude: number | null
          region_id: string | null
          seller_id: string
          slug: string
          social_platform: string | null
          social_url: string | null
          state: string | null
          tagline: string | null
          updated_at: string
          website_url: string | null
        }
        ComputedFields: never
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
          latitude?: number | null
          location_precision?: string
          logo_path?: string | null
          longitude?: number | null
          region_id?: string | null
          seller_id: string
          slug: string
          social_platform?: string | null
          social_url?: string | null
          state?: string | null
          tagline?: string | null
          updated_at?: string
          website_url?: string | null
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
          latitude?: number | null
          location_precision?: string
          logo_path?: string | null
          longitude?: number | null
          region_id?: string | null
          seller_id?: string
          slug?: string
          social_platform?: string | null
          social_url?: string | null
          state?: string | null
          tagline?: string | null
          updated_at?: string
          website_url?: string | null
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
        ComputedFields: never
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
      subregions: {
        Row: {
          admin_label: string
          admin_level: number
          aliases: string[]
          bbox: Json | null
          canonical_subregion_id: string | null
          code: string | null
          created_at: string
          id: string
          is_active: boolean
          latitude: number | null
          longitude: number | null
          name: string
          region_id: string
          source_id: string | null
          source_name: string | null
          source_updated_at: string | null
          type: string
        }
        ComputedFields: never
        Insert: {
          admin_label?: string
          admin_level?: number
          aliases?: string[]
          bbox?: Json | null
          canonical_subregion_id?: string | null
          code?: string | null
          created_at?: string
          id?: string
          is_active?: boolean
          latitude?: number | null
          longitude?: number | null
          name: string
          region_id: string
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
          type?: string
        }
        Update: {
          admin_label?: string
          admin_level?: number
          aliases?: string[]
          bbox?: Json | null
          canonical_subregion_id?: string | null
          code?: string | null
          created_at?: string
          id?: string
          is_active?: boolean
          latitude?: number | null
          longitude?: number | null
          name?: string
          region_id?: string
          source_id?: string | null
          source_name?: string | null
          source_updated_at?: string | null
          type?: string
        }
        Relationships: [
          {
            foreignKeyName: "subregions_canonical_subregion_id_fkey"
            columns: ["canonical_subregion_id"]
            isOneToOne: false
            referencedRelation: "subregions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "subregions_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
        ]
      }
      subscription_coin_reservations: {
        Row: {
          coin_amount: number
          coin_value_amount: number
          created_at: string
          currency_code: string
          expires_at: string
          id: string
          idempotency_key: string | null
          payment_mode: string
          payment_submission_id: string | null
          plan_id: string
          remaining_cash_amount: number
          seller_id: string
          status: string
          transaction_id: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          coin_amount: number
          coin_value_amount: number
          created_at?: string
          currency_code?: string
          expires_at?: string
          id?: string
          idempotency_key?: string | null
          payment_mode: string
          payment_submission_id?: string | null
          plan_id: string
          remaining_cash_amount?: number
          seller_id: string
          status?: string
          transaction_id?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          coin_amount?: number
          coin_value_amount?: number
          created_at?: string
          currency_code?: string
          expires_at?: string
          id?: string
          idempotency_key?: string | null
          payment_mode?: string
          payment_submission_id?: string | null
          plan_id?: string
          remaining_cash_amount?: number
          seller_id?: string
          status?: string
          transaction_id?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "subscription_coin_reservations_payment_submission_id_fkey"
            columns: ["payment_submission_id"]
            isOneToOne: false
            referencedRelation: "payment_submissions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "subscription_coin_reservations_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "plans"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "subscription_coin_reservations_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "subscription_coin_reservations_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: false
            referencedRelation: "coin_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "subscription_coin_reservations_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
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
        ComputedFields: never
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
      support_case_messages: {
        Row: {
          body: string
          case_id: string
          created_at: string
          id: string
          is_internal_note: boolean
          sender_type: string
          sender_user_id: string | null
        }
        ComputedFields: never
        Insert: {
          body: string
          case_id: string
          created_at?: string
          id?: string
          is_internal_note?: boolean
          sender_type: string
          sender_user_id?: string | null
        }
        Update: {
          body?: string
          case_id?: string
          created_at?: string
          id?: string
          is_internal_note?: boolean
          sender_type?: string
          sender_user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "support_case_messages_case_id_fkey"
            columns: ["case_id"]
            isOneToOne: false
            referencedRelation: "support_cases"
            referencedColumns: ["id"]
          },
        ]
      }
      support_cases: {
        Row: {
          assigned_admin_id: string | null
          callback_completed_at: string | null
          callback_completed_by: string | null
          callback_context: string | null
          callback_phone: string | null
          callback_requested: boolean
          category: string
          contact_email: string | null
          contact_name: string | null
          contact_phone: string | null
          created_at: string
          id: string
          initial_message: string
          preferred_contact_method: string
          reference_code: string
          requester_role: string
          resolved_at: string | null
          seller_id: string | null
          session_id: string | null
          status: string
          subject: string | null
          updated_at: string
          user_id: string | null
          whatsapp_escalated_at: string | null
        }
        ComputedFields: never
        Insert: {
          assigned_admin_id?: string | null
          callback_completed_at?: string | null
          callback_completed_by?: string | null
          callback_context?: string | null
          callback_phone?: string | null
          callback_requested?: boolean
          category?: string
          contact_email?: string | null
          contact_name?: string | null
          contact_phone?: string | null
          created_at?: string
          id?: string
          initial_message: string
          preferred_contact_method?: string
          reference_code: string
          requester_role?: string
          resolved_at?: string | null
          seller_id?: string | null
          session_id?: string | null
          status?: string
          subject?: string | null
          updated_at?: string
          user_id?: string | null
          whatsapp_escalated_at?: string | null
        }
        Update: {
          assigned_admin_id?: string | null
          callback_completed_at?: string | null
          callback_completed_by?: string | null
          callback_context?: string | null
          callback_phone?: string | null
          callback_requested?: boolean
          category?: string
          contact_email?: string | null
          contact_name?: string | null
          contact_phone?: string | null
          created_at?: string
          id?: string
          initial_message?: string
          preferred_contact_method?: string
          reference_code?: string
          requester_role?: string
          resolved_at?: string | null
          seller_id?: string | null
          session_id?: string | null
          status?: string
          subject?: string | null
          updated_at?: string
          user_id?: string | null
          whatsapp_escalated_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "support_cases_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
        ]
      }
      support_faqs: {
        Row: {
          answer: string
          category: string
          created_at: string
          id: string
          is_published: boolean
          question: string
          sort_order: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          answer: string
          category: string
          created_at?: string
          id?: string
          is_published?: boolean
          question: string
          sort_order?: number
          updated_at?: string
        }
        Update: {
          answer?: string
          category?: string
          created_at?: string
          id?: string
          is_published?: boolean
          question?: string
          sort_order?: number
          updated_at?: string
        }
        Relationships: []
      }
      support_guides: {
        Row: {
          body_content: string
          category: string
          created_at: string
          heading: string
          id: string
          is_published: boolean
          media_url: string | null
          short_description: string
          slug: string
          sort_order: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          body_content: string
          category?: string
          created_at?: string
          heading: string
          id?: string
          is_published?: boolean
          media_url?: string | null
          short_description?: string
          slug: string
          sort_order?: number
          updated_at?: string
        }
        Update: {
          body_content?: string
          category?: string
          created_at?: string
          heading?: string
          id?: string
          is_published?: boolean
          media_url?: string | null
          short_description?: string
          slug?: string
          sort_order?: number
          updated_at?: string
        }
        Relationships: []
      }
      user_location_preferences: {
        Row: {
          city_id: string | null
          country_code: string | null
          latitude: number | null
          locality_id: string | null
          location_label: string | null
          location_precision: string
          location_source: string
          longitude: number | null
          region_id: string | null
          share_precise_location: boolean
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          city_id?: string | null
          country_code?: string | null
          latitude?: number | null
          locality_id?: string | null
          location_label?: string | null
          location_precision?: string
          location_source?: string
          longitude?: number | null
          region_id?: string | null
          share_precise_location?: boolean
          updated_at?: string
          user_id: string
        }
        Update: {
          city_id?: string | null
          country_code?: string | null
          latitude?: number | null
          locality_id?: string | null
          location_label?: string | null
          location_precision?: string
          location_source?: string
          longitude?: number | null
          region_id?: string | null
          share_precise_location?: boolean
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_location_preferences_city_id_fkey"
            columns: ["city_id"]
            isOneToOne: false
            referencedRelation: "cities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_location_preferences_country_code_fkey"
            columns: ["country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "user_location_preferences_locality_id_fkey"
            columns: ["locality_id"]
            isOneToOne: false
            referencedRelation: "geo_localities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_location_preferences_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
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
        ComputedFields: never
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
        ComputedFields: never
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
          evidence: NonNullable<Json>
          id: string
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          seller_id: string
          status: Database["public"]["Enums"]["verification_status"]
          workflow_state: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          evidence?: NonNullable<Json>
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
          evidence?: NonNullable<Json>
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
      wallets: {
        Row: {
          balance: number
          billing_country_code: string | null
          billing_country_confirmed_at: string | null
          created_at: string
          freeze_reason: string | null
          frozen_at: string | null
          frozen_by: string | null
          id: string
          purchase_hold: boolean
          purchase_hold_at: string | null
          purchase_hold_reason: string | null
          reserved_balance: number
          seller_id: string | null
          status: string
          updated_at: string
          user_id: string
          wallet_type: string
        }
        ComputedFields: never
        Insert: {
          balance?: number
          billing_country_code?: string | null
          billing_country_confirmed_at?: string | null
          created_at?: string
          freeze_reason?: string | null
          frozen_at?: string | null
          frozen_by?: string | null
          id?: string
          purchase_hold?: boolean
          purchase_hold_at?: string | null
          purchase_hold_reason?: string | null
          reserved_balance?: number
          seller_id?: string | null
          status?: string
          updated_at?: string
          user_id: string
          wallet_type?: string
        }
        Update: {
          balance?: number
          billing_country_code?: string | null
          billing_country_confirmed_at?: string | null
          created_at?: string
          freeze_reason?: string | null
          frozen_at?: string | null
          frozen_by?: string | null
          id?: string
          purchase_hold?: boolean
          purchase_hold_at?: string | null
          purchase_hold_reason?: string | null
          reserved_balance?: number
          seller_id?: string | null
          status?: string
          updated_at?: string
          user_id?: string
          wallet_type?: string
        }
        Relationships: [
          {
            foreignKeyName: "wallets_billing_country_code_fkey"
            columns: ["billing_country_code"]
            isOneToOne: false
            referencedRelation: "countries"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "wallets_frozen_by_fkey"
            columns: ["frozen_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "wallets_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "sellers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "wallets_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      zitro_refresh_schedule_backup_20261222: {
        Row: {
          id: string | null
          interval_hours: number | null
          next_refresh_at: string | null
        }
        ComputedFields: never
        Insert: {
          id?: string | null
          interval_hours?: number | null
          next_refresh_at?: string | null
        }
        Update: {
          id?: string | null
          interval_hours?: number | null
          next_refresh_at?: string | null
        }
        Relationships: []
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      _attach_marketer_business_for_seller: {
        Args: { p_seller_id: string }
        Returns: string
      }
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
          a: Omit<
            Database["public"]["Tables"]["customer_service_assignments"]["Row"],
            Database["public"]["Tables"]["customer_service_assignments"]["ComputedFields"]
          >
          p_city: string
          p_country: string
          p_region: string
        }
        Returns: boolean
      }
      _cs_my_assignment: {
        Args: Record<PropertyKey, never>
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
          a: Omit<
            Database["public"]["Tables"]["customer_service_assignments"]["Row"],
            Database["public"]["Tables"]["customer_service_assignments"]["ComputedFields"]
          >
          p_target: string
        }
        Returns: string
      }
      _evaluate_marketer_milestones_for_seller: {
        Args: { p_seller_id: string }
        Returns: undefined
      }
      _flag_marketer_fraud: {
        Args: {
          p_business_attribution_id: string
          p_evidence: Json
          p_flag_type: string
          p_idempotency_key?: string
          p_marketer_id: string
          p_seller_id: string
          p_severity: string
          p_user_id: string
        }
        Returns: string
      }
      _generate_marketer_earning_for_milestone: {
        Args: { p_initial_status?: string; p_milestone_id: string }
        Returns: string
      }
      _is_trusted_backend: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      _normalize_seo_path: { Args: { p_path: string }; Returns: string }
      _record_seo_url_redirect: {
        Args: {
          p_category_slug?: string
          p_entity_id: string
          p_entity_title?: string
          p_entity_type: string
          p_http_status: number
          p_old_path: string
          p_reason: string
          p_seller_slug?: string
          p_subcategory_slug?: string
          p_target_path: string
        }
        Returns: undefined
      }
      _record_storefront_slug_redirect: {
        Args: { p_new_slug: string; p_old_slug: string; p_seller: string }
        Returns: boolean
      }
      _resolve_account_country_code: {
        Args: { p_user_id: string }
        Returns: string
      }
      _resolve_promotion_icon_key: {
        Args: { p_tier_code: string }
        Returns: string
      }
      _safe_notify_marketer: {
        Args: {
          p_action_url?: string
          p_body: string
          p_idempotency_key?: string
          p_is_mandatory?: boolean
          p_metadata?: Json
          p_source_id: string
          p_source_type: string
          p_title: string
          p_type: string
          p_user_id: string
        }
        Returns: undefined
      }
      _sync_marketer_contract_expiry: {
        Args: { p_marketer_id?: string }
        Returns: number
      }
      _write_marketer_audit: {
        Args: {
          p_action: string
          p_actor_role: string
          p_actor_user_id: string
          p_details?: Json
          p_entity_id: string
          p_entity_type: string
          p_marketer_id: string
        }
        Returns: undefined
      }
      activate_listing_promotion: {
        Args: { p_budget_coins: number; p_promotion_id: string }
        Returns: Json
      }
      activate_seller_plan: {
        Args: {
          p_duration?: string
          p_plan_id: string
          p_reason?: string
          p_seller_id: string
        }
        Returns: string
      }
      activate_subscription_submission: {
        Args: {
          p_actor_id?: string
          p_is_system?: boolean
          p_reason?: string
          p_submission_id: string
        }
        Returns: string
      }
      active_seller_subscription_id: {
        Args: { _seller: string }
        Returns: string
      }
      add_my_marketer_business_note: {
        Args: { p_business_attribution_id: string; p_note: string }
        Returns: string
      }
      add_support_case_message: {
        Args: {
          p_body: string
          p_case_id: string
          p_is_internal_note?: boolean
          p_session_id?: string
        }
        Returns: Json
      }
      admin_add_marketer_note: {
        Args: {
          p_business_attribution_id: string
          p_note: string
          p_visibility?: string
        }
        Returns: string
      }
      admin_adjust_wallet: {
        Args: {
          p_amount: number
          p_direction: string
          p_owner_override?: boolean
          p_reason: string
          p_reference?: string
          p_user_id: string
        }
        Returns: Json
      }
      admin_apply_marketplace_transition: {
        Args: { p_dry_run?: boolean; p_reason?: string }
        Returns: Json
      }
      admin_assign_marketer: {
        Args: {
          p_acquisition_code?: string
          p_contract_days?: number
          p_create_initial_contract?: boolean
          p_notes?: string
          p_paid_sub_amount?: number
          p_preferred_currency?: string
          p_six_products_amount?: number
          p_status?: string
          p_user_id: string
          p_verified_reg_amount?: number
        }
        Returns: Json
      }
      admin_cancel_marketer_contract: {
        Args: { p_contract_id: string; p_reason?: string }
        Returns: Json
      }
      admin_cancel_seller_subscription: {
        Args: {
          p_mode?: string
          p_reason?: string
          p_seller_id: string
          p_subscription_id?: string
        }
        Returns: Json
      }
      admin_clear_purchase_hold: {
        Args: { p_reason: string; p_user_id: string }
        Returns: Json
      }
      admin_complete_marketer_payout: {
        Args: {
          p_note?: string
          p_payment_method?: string
          p_payment_reference: string
          p_payment_request_id: string
        }
        Returns: Json
      }
      admin_configure_promotion_tuner_tiers: {
        Args: { p_country_code: string; p_reason: string; p_tiers: Json }
        Returns: Json
      }
      admin_contact_channel_summary: {
        Args: {
          p_end?: string
          p_limit?: number
          p_offset?: number
          p_start?: string
        }
        Returns: Json
      }
      admin_create_or_renew_marketer_contract: {
        Args: {
          p_currency_code?: string
          p_duration_days?: number
          p_marketer_id: string
          p_notes?: string
          p_paid_sub_amount?: number
          p_six_products_amount?: number
          p_starts_at?: string
          p_verified_reg_amount?: number
        }
        Returns: Json
      }
      admin_create_push_campaign:
        | {
            Args: {
              p_body: string
              p_category_id?: string
              p_city?: string
              p_confirm?: boolean
              p_country_code?: string
              p_destination_url: string
              p_image_url?: string
              p_niche_id?: string
              p_region?: string
              p_title: string
            }
            Returns: string
          }
        | {
            Args: {
              p_account_type?: string
              p_body: string
              p_category_id?: string
              p_city?: string
              p_confirm?: boolean
              p_country_code?: string
              p_destination_url: string
              p_image_url?: string
              p_niche_id?: string
              p_region?: string
              p_title: string
            }
            Returns: string
          }
      admin_create_push_campaign_geo: {
        Args: {
          p_account_type?: string
          p_body: string
          p_category_id?: string
          p_city?: string
          p_city_id?: string
          p_confirm?: boolean
          p_country_code?: string
          p_destination_url: string
          p_image_url?: string
          p_locality_id?: string
          p_niche_id?: string
          p_region?: string
          p_region_id?: string
          p_target_latitude?: number
          p_target_longitude?: number
          p_target_radius_km?: number
          p_title: string
        }
        Returns: string
      }
      admin_customer_service_directory: {
        Args: {
          p_agent_id?: string
          p_country?: string
          p_directory?: string
          p_limit?: number
          p_offset?: number
          p_q?: string
          p_status?: string
        }
        Returns: {
          active_plan_name: string
          assigned_agent_id: string
          assigned_agent_name: string
          city_name: string
          country_code: string
          cs_status: string
          directory: string
          display_name: string
          email: string
          has_three_products: boolean
          is_paid_active: boolean
          joined_at: string
          last_contact_at: string
          last_inspection_outcome: string
          last_outcome: string
          marketer_id: string
          marketer_name: string
          phone: string
          published_count: number
          qualifying_count: number
          region_name: string
          store_name: string
          store_slug: string
          total_count: number
          user_id: string
        }[]
      }
      admin_customer_service_escalations: {
        Args: { p_category?: string; p_priority?: string; p_status?: string }
        Returns: {
          agent_name: string
          agent_user_id: string
          assigned_name: string
          assigned_to: string
          case_number: string
          category: string
          created_at: string
          description: string
          evidence_urls: string[]
          id: string
          priority: string
          resolution_notes: string
          resolved_at: string
          status: string
          target_email: string
          target_name: string
          target_user_id: string
          title: string
          transaction_reference: string
        }[]
      }
      admin_customer_service_feedback_list: {
        Args: { p_agent_id?: string; p_category?: string }
        Returns: {
          agent_name: string
          agent_user_id: string
          category: string
          created_at: string
          feedback_text: string
          id: string
          plan_objection_details: string
          target_name: string
          target_user_id: string
        }[]
      }
      admin_customer_service_log_qc_review: {
        Args: {
          p_agent: string
          p_corrective_action?: string
          p_inspection_id?: string
          p_is_contact_correct?: boolean
          p_is_genuine?: boolean
          p_is_plan_accurate?: boolean
          p_is_showroom_inspected?: boolean
          p_is_sub_status_correct?: boolean
          p_is_three_product?: boolean
          p_notes?: string
          p_rating?: number
          p_target: string
        }
        Returns: string
      }
      admin_customer_service_overview: {
        Args: { p_since?: string }
        Returns: {
          active_representatives: number
          awaiting_payment: number
          awaiting_response: number
          awaiting_review: number
          businesses_contacted: number
          completed_showrooms: number
          follow_ups_due: number
          incomplete_showrooms: number
          interested_businesses: number
          new_registrations: number
          open_escalations: number
          overdue_follow_ups: number
          resolved_escalations: number
          revoked_representatives: number
          total_businesses_pipeline: number
          total_representatives: number
          verified_paid_subscribers: number
        }[]
      }
      admin_customer_service_rep_dossier: {
        Args: { p_agent_id: string }
        Returns: Json
      }
      admin_customer_service_resolve_escalation: {
        Args: {
          p_assigned_to?: string
          p_escalation_id: string
          p_resolution_notes?: string
          p_status: string
        }
        Returns: undefined
      }
      admin_get_account_detail: {
        Args: { p_account_id?: string; p_user_id?: string }
        Returns: Json
      }
      admin_get_coin_overview: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_get_discovery_oversight: {
        Args: {
          p_preview_city?: string
          p_preview_country?: string
          p_preview_state?: string
        }
        Returns: Json
      }
      admin_get_marketer_detail: {
        Args: { p_marketer_id: string }
        Returns: Json
      }
      admin_get_marketer_overview: {
        Args: { p_date_from?: string; p_date_to?: string; p_status?: string }
        Returns: Json
      }
      admin_get_referral_overview: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_risk_filter?: string
          p_search?: string
        }
        Returns: Json
      }
      admin_get_social_moderation_overview: {
        Args: { p_limit?: number; p_offset?: number; p_search?: string }
        Returns: Json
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
      admin_list_accounts_v2: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_q?: string
          p_role?: string
          p_search?: string
        }
        Returns: {
          active_subscription_id: string
          cancel_at_period_end: boolean
          city_name: string
          country_code: string
          created_at: string
          display_name: string
          email: string
          expires_at: string
          full_name: string
          is_admin: boolean
          is_marketer: boolean
          is_verified: boolean
          mode: Database["public"]["Enums"]["seller_mode"]
          niche_id: string
          niche_name: string
          phone: string
          plan_name: string
          refresh_interval_hours: number
          refresh_policy_source: string
          seller_id: string
          seller_mode: Database["public"]["Enums"]["seller_mode"]
          seller_status: Database["public"]["Enums"]["seller_status"]
          state_name: string
          store_name: string
          store_slug: string
          storefront_name: string
          storefront_slug: string
          subscription_expires_at: string
          subscription_status: string
          total_count: number
          user_id: string
        }[]
      }
      admin_list_coin_purchase_orders: {
        Args: { p_status?: string }
        Returns: Json
      }
      admin_list_coin_staff_roles: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_list_customer_service_assignments: {
        Args: Record<PropertyKey, never>
        Returns: {
          agent_user_id: string
          city_ids: string[]
          city_names: string[]
          contacts_30d: number
          contacts_total: number
          conversions_count: number
          country_codes: string[]
          created_at: string
          display_name: string
          email: string
          inspections_count: number
          is_enabled: boolean
          last_activity_at: string
          note: string
          open_escalations: number
          overdue_follow_ups: number
          region_ids: string[]
          region_names: string[]
          showrooms_completed: number
          updated_at: string
        }[]
      }
      admin_list_customer_service_identities: {
        Args: Record<PropertyKey, never>
        Returns: {
          agent_user_id: string
          customer_service_display_name: string
        }[]
      }
      admin_list_sellers_for_protection: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_manage_staff_role: {
        Args: {
          p_active: boolean
          p_reason: string
          p_role: string
          p_target_user_id: string
        }
        Returns: Json
      }
      admin_moderate: {
        Args: { p_action: string; p_id: string; p_kind: string; p_note: string }
        Returns: string
      }
      admin_moderate_comment: {
        Args: { p_action: string; p_comment_id: string; p_reason: string }
        Returns: Json
      }
      admin_overview: { Args: { p_days?: number }; Returns: Json }
      admin_preview_marketplace_transition: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_push_campaign_preview:
        | {
            Args: {
              p_category_id?: string
              p_city?: string
              p_country_code?: string
              p_niche_id?: string
              p_region?: string
            }
            Returns: number
          }
        | {
            Args: {
              p_account_type?: string
              p_category_id?: string
              p_city?: string
              p_country_code?: string
              p_niche_id?: string
              p_region?: string
            }
            Returns: number
          }
      admin_push_campaign_preview_geo: {
        Args: {
          p_account_type?: string
          p_category_id?: string
          p_city?: string
          p_city_id?: string
          p_country_code?: string
          p_locality_id?: string
          p_niche_id?: string
          p_region?: string
          p_region_id?: string
          p_target_latitude?: number
          p_target_longitude?: number
          p_target_radius_km?: number
        }
        Returns: number
      }
      admin_push_campaign_report: {
        Args: { p_campaign_id: string }
        Returns: Json
      }
      admin_push_campaign_reports: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_push_system_overview: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_reassign_marketer_attribution: {
        Args: {
          p_business_attribution_id: string
          p_new_marketer_id: string
          p_reason: string
        }
        Returns: Json
      }
      admin_reconcile_all_wallets: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_reject_coin_purchase_order: {
        Args: { p_order_id: string; p_reason: string }
        Returns: Json
      }
      admin_resolve_comment_report: {
        Args: { p_decision: string; p_reason: string; p_report_id: string }
        Returns: Json
      }
      admin_resolve_order_discrepancy: {
        Args: { p_notes: string; p_order_id: string }
        Returns: Json
      }
      admin_reverse_coin_gift: {
        Args: { p_gift_id: string; p_reason: string }
        Returns: Json
      }
      admin_reverse_referral_reward: {
        Args: { p_reason: string; p_reward_id: string }
        Returns: Json
      }
      admin_review_marketer_earning: {
        Args: { p_decision: string; p_earning_id: string; p_note?: string }
        Returns: Json
      }
      admin_review_marketer_fraud_flag: {
        Args: { p_flag_id: string; p_note?: string; p_status: string }
        Returns: Json
      }
      admin_review_marketer_milestone: {
        Args: {
          p_decision: string
          p_milestone_id: string
          p_note?: string
          p_release_available?: boolean
        }
        Returns: Json
      }
      admin_review_marketer_payment_request: {
        Args: {
          p_decision: string
          p_note?: string
          p_payment_request_id: string
        }
        Returns: Json
      }
      admin_review_referral_reward: {
        Args: { p_decision: string; p_reason: string; p_reward_id: string }
        Returns: Json
      }
      admin_revoke_customer_service_assignment: {
        Args: { p_reason?: string; p_user: string }
        Returns: undefined
      }
      admin_rollback_marketplace_transition: {
        Args: { p_reason?: string; p_run_id?: string }
        Returns: Json
      }
      admin_save_customer_service_representative: {
        Args: {
          p_city_ids?: string[]
          p_country_codes: string[]
          p_display_name: string
          p_note?: string
          p_region_ids?: string[]
          p_user: string
        }
        Returns: string
      }
      admin_search_accounts_for_marketer: {
        Args: { p_limit?: number; p_search?: string }
        Returns: Json
      }
      admin_set_coin_emergency_flag: {
        Args: { p_enabled: boolean; p_key: string; p_reason: string }
        Returns: Json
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
      admin_set_discovery_visibility_weights: {
        Args: {
          p_exclude_free_from_search: boolean
          p_free_multiplier: number
          p_paid_baseline: number
          p_promoted_step_increment: number
          p_protected_multiplier: number
          p_reason: string
        }
        Returns: Json
      }
      admin_set_keep_showroom_active: {
        Args: {
          p_enabled: boolean
          p_plan_id?: string
          p_reason?: string
          p_seller_id: string
          p_standard_duration_days?: number
          p_standard_price?: number
          p_until?: string
        }
        Returns: Json
      }
      admin_set_marketer_status: {
        Args: { p_marketer_id: string; p_reason?: string; p_status: string }
        Returns: Json
      }
      admin_set_referral_code_status: {
        Args: { p_code_id: string; p_reason: string; p_status: string }
        Returns: Json
      }
      admin_set_seller_niche:
        | {
            Args: { p_niche_id: string; p_seller_id: string }
            Returns: undefined
          }
        | {
            Args: { p_niche_id: string; p_reason: string; p_seller_id: string }
            Returns: Json
          }
      admin_set_seller_refresh_policy: {
        Args: {
          p_manual_enabled?: boolean
          p_manual_refresh_enabled?: boolean
          p_override_hours?: number
          p_reason?: string
          p_seller_id: string
        }
        Returns: Json
      }
      admin_set_seller_status: {
        Args: {
          p_reason: string
          p_seller: string
          p_status: Database["public"]["Enums"]["seller_status"]
        }
        Returns: undefined
      }
      admin_set_wallet_status: {
        Args: { p_reason: string; p_status: string; p_user_id: string }
        Returns: Json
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
        Args: Record<PropertyKey, never>
        Returns: {
          entity_id: string
          listings: number
          services: number
        }[]
      }
      admin_trigger_seller_refresh: {
        Args: {
          p_force?: boolean
          p_item_id?: string
          p_item_kind?: string
          p_reason?: string
          p_seller_id: string
        }
        Returns: Json
      }
      admin_update_account_profile: {
        Args: {
          p_account_id?: string
          p_city?: string
          p_city_id?: string
          p_country_code?: string
          p_display_name?: string
          p_full_name?: string
          p_is_verified?: boolean
          p_locale?: string
          p_phone?: string
          p_phone_e164?: string
          p_reason?: string
          p_region_id?: string
          p_state?: string
          p_store_bio?: string
          p_store_display_name?: string
          p_store_identity_type?: string
          p_store_tagline?: string
          p_storefront_bio?: string
          p_storefront_name?: string
          p_storefront_tagline?: string
          p_timezone?: string
          p_user_id?: string
          p_whatsapp_e164?: string
        }
        Returns: Json
      }
      admin_update_coin_activity_rule: {
        Args: {
          p_coin_amount: number
          p_is_active: boolean
          p_reason: string
          p_rule_id: string
        }
        Returns: Json
      }
      admin_update_coin_package: {
        Args: {
          p_is_active: boolean
          p_is_popular: boolean
          p_package_id: string
          p_price_amount: number
          p_reason: string
        }
        Returns: Json
      }
      admin_update_listing_taxonomy:
        | {
            Args: {
              p_category_id?: string
              p_item_ids?: string[]
              p_item_kind?: string
              p_listing_id?: string
              p_reason?: string
              p_subcategory_id?: string
            }
            Returns: Json
          }
        | {
            Args: {
              p_category_id: string
              p_item_ids: string[]
              p_item_kind: string
              p_reason?: string
              p_subcategory_id?: string
            }
            Returns: Json
          }
      admin_update_marketer_compensation_rule: {
        Args: {
          p_amount: number
          p_contract_id: string
          p_currency_code?: string
          p_is_enabled?: boolean
          p_milestone_type: string
          p_notes?: string
        }
        Returns: Json
      }
      admin_update_referral_reward_rule: {
        Args: {
          p_admin_notes?: string
          p_auto_hold_on_risk?: boolean
          p_is_enabled: boolean
          p_min_subscription_amount?: number
          p_product_threshold?: number
          p_reason?: string
          p_requires_manual_review?: boolean
          p_reward_coins: number
          p_rule_id: string
        }
        Returns: {
          admin_notes: string | null
          auto_hold_on_risk: boolean
          config_version: number
          created_at: string
          description: string | null
          effective_from: string
          effective_to: string | null
          first_paid_subscription_only: boolean
          id: string
          is_enabled: boolean
          milestone_key: string
          min_subscription_amount: number
          name: string
          product_threshold: number
          recipient_role: string
          requires_manual_review: boolean
          reward_coins: number
          rule_key: string
          updated_at: string
          updated_by: string | null
        }
        SetofOptions: {
          from: "*"
          to: "referral_reward_rules"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      admin_update_referral_risk_status: {
        Args: {
          p_attribution_id: string
          p_reason: string
          p_risk_classification: string
          p_suspend_referrer_code?: boolean
        }
        Returns: Json
      }
      admin_update_support_case: {
        Args: {
          p_assigned_admin_id?: string
          p_case_id: string
          p_internal_note?: string
          p_mark_callback_completed?: boolean
          p_status?: string
        }
        Returns: Json
      }
      admin_upsert_coin_campaign_rule: {
        Args: {
          p_click_coin_cost: number
          p_country_code: string
          p_geo_scope_level: string
          p_is_active: boolean
          p_max_products_allowed: number
          p_min_starting_coins_base: number
          p_objective: string
          p_per_product_coins_increment: number
          p_reason: string
        }
        Returns: Json
      }
      admin_upsert_coin_click_pricing: {
        Args: {
          p_action_key: string
          p_coin_cost: number
          p_country_code: string
          p_description?: string
          p_display_name?: string
          p_is_active: boolean
          p_reason: string
        }
        Returns: Json
      }
      admin_upsert_coin_promotion_tier: {
        Args: {
          p_banner_label: string
          p_click_coin_cost: number
          p_click_price_fiat: number
          p_country_code: string
          p_is_active: boolean
          p_reason: string
          p_refresh_interval_hours: number
          p_ring_key: string
          p_tier_code: string
          p_tier_label: string
          p_tuner_step_order: number
        }
        Returns: Json
      }
      admin_upsert_coin_rate: {
        Args: {
          p_country_code: string
          p_currency_code: string
          p_currency_symbol: string
          p_is_active: boolean
          p_max_coins_purchase?: number
          p_min_coins_purchase: number
          p_price_per_coin: number
          p_promotions_enabled?: boolean
          p_purchases_enabled?: boolean
          p_reason: string
        }
        Returns: Json
      }
      admin_verify_attributed_business: {
        Args: {
          p_business_attribution_id: string
          p_decision: string
          p_note?: string
          p_release_available?: boolean
        }
        Returns: Json
      }
      admin_whatsapp_engagement_analytics: {
        Args: {
          p_end?: string
          p_limit?: number
          p_offset?: number
          p_start?: string
        }
        Returns: Json
      }
      cancel_coin_purchase_order: {
        Args: { p_order_id: string; p_reason?: string }
        Returns: Json
      }
      check_and_activate_due_submissions: {
        Args: { p_seller_id?: string }
        Returns: number
      }
      claim_coin_purchase_order: { Args: { p_order_id: string }; Returns: Json }
      claim_push_campaign_recipients: {
        Args: { p_campaign_id: string; p_limit?: number }
        Returns: {
          attempts: number
          recipient_id: string
          user_id: string
        }[]
      }
      claim_push_dispatch_batch: {
        Args: { p_limit?: number }
        Returns: {
          attempts: number
          notification_id: string
          outbox_id: string
          user_id: string
        }[]
      }
      claim_seo_discovery_queue: {
        Args: { p_batch_size?: number; p_lock_seconds?: number }
        Returns: {
          attempts: number
          canonical_url: string
          entity_id: string
          entity_type: string
          event_type: string
          id: string
        }[]
      }
      commit_marketer_user_attribution: {
        Args: {
          p_code: string
          p_device_signal?: string
          p_network_signal?: string
          p_source?: string
        }
        Returns: Json
      }
      commit_referral_attribution: {
        Args: {
          p_code: string
          p_device_signal?: string
          p_method?: string
          p_network_signal?: string
          p_referred_user_id: string
        }
        Returns: Json
      }
      complete_push_campaign_recipient: {
        Args: { p_error?: string; p_recipient_id: string; p_status: string }
        Returns: undefined
      }
      complete_push_dispatch: {
        Args: { p_error?: string; p_outbox_id: string; p_status: string }
        Returns: undefined
      }
      compute_location_tier: {
        Args: {
          p_item_city: string
          p_item_continent: string
          p_item_country: string
          p_item_lat: number
          p_item_lng: number
          p_item_precision: string
          p_item_state: string
          p_target_city: string
          p_target_continent: string
          p_target_country: string
          p_target_lat: number
          p_target_lng: number
          p_target_state: string
        }
        Returns: number
      }
      confirm_coin_settlement_webhook: {
        Args: {
          p_bank_settlement_reference: string
          p_event_key: string
          p_payment_reference: string
          p_provider: string
          p_raw_payload?: Json
          p_verified_amount: number
          p_verified_currency: string
        }
        Returns: Json
      }
      confirm_second_review_purchase_order: {
        Args: { p_notes: string; p_order_id: string }
        Returns: Json
      }
      confirm_wallet_billing_country: {
        Args: { p_country_code: string }
        Returns: Json
      }
      create_campaign_quote: {
        Args: {
          p_objective: string
          p_product_quantity?: number
          p_selected_listing_ids?: string[]
          p_target_category_id?: string
          p_target_city_id?: string
          p_target_country_code: string
          p_target_locality_id?: string
          p_target_region_id?: string
        }
        Returns: Json
      }
      create_coin_purchase_order: {
        Args: {
          p_country_code?: string
          p_custom_amount?: number
          p_custom_coins?: number
          p_idempotency_key?: string
          p_package_id?: string
          p_payment_channel?: string
        }
        Returns: Json
      }
      create_global_seller_identity:
        | {
            Args: {
              p_bio?: string
              p_call_phone: string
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
        | {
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
      create_listing_comment: {
        Args: {
          p_body: string
          p_entity_id: string
          p_entity_type: string
          p_parent_comment_id?: string
        }
        Returns: Json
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
      create_support_case: {
        Args: {
          p_category?: string
          p_contact_email?: string
          p_contact_name?: string
          p_contact_phone?: string
          p_initial_message: string
          p_session_id?: string
          p_subject?: string
        }
        Returns: Json
      }
      credit_coins: {
        Args: {
          p_amount: number
          p_idempotency_key: string
          p_metadata?: Json
          p_reference?: string
          p_source_account?: string
          p_type: string
          p_user_id: string
        }
        Returns: {
          amount: number
          beneficiary_user_id: string | null
          created_at: string
          id: string
          idempotency_key: string
          metadata: NonNullable<Json>
          reference: string | null
          reversal_of_transaction_id: string | null
          status: string
          transaction_type: string
          user_id: string
          wallet_id: string | null
        }
        SetofOptions: {
          from: "*"
          to: "coin_transactions"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      customer_service_complete_follow_up: {
        Args: { p_follow_up_id: string; p_notes?: string; p_outcome: string }
        Returns: undefined
      }
      customer_service_contact_history: {
        Args: { p_limit?: number; p_target: string }
        Returns: {
          agent_name: string
          channel: string
          created_at: string
          customer_response: string
          id: string
          next_follow_up_at: string
          note: string
          outcome: string
          questions_raised: string
          subscription_interest: string
          template_key: string
        }[]
      }
      customer_service_directory: {
        Args: {
          p_directory: string
          p_limit?: number
          p_offset?: number
          p_q?: string
          p_status?: string
        }
        Returns: {
          acquisition_code: string
          active_plan_id: string
          active_plan_name: string
          city_name: string
          country_code: string
          cs_status: string
          directory: string
          display_name: string
          do_not_contact: boolean
          draft_count: number
          email: string
          has_avatar: boolean
          has_bio: boolean
          has_cover: boolean
          has_location: boolean
          has_three_products: boolean
          is_paid_active: boolean
          is_verified: boolean
          joined_at: string
          last_channel: string
          last_contact_at: string
          last_inspection_at: string
          last_inspection_outcome: string
          last_outcome: string
          marketer_id: string
          marketer_name: string
          next_follow_up_at: string
          open_escalations_count: number
          phone: string
          published_count: number
          qualifying_count: number
          region_name: string
          rejected_count: number
          seller_status: string
          store_name: string
          store_slug: string
          total_count: number
          user_id: string
        }[]
      }
      customer_service_directory_metadata: {
        Args: { p_targets: string[] }
        Returns: {
          display_plan_name: string
          niche_name: string
          target_user_id: string
        }[]
      }
      customer_service_feedback_history: {
        Args: { p_limit?: number; p_target: string }
        Returns: {
          agent_name: string
          category: string
          created_at: string
          feedback_text: string
          id: string
          plan_objection_details: string
        }[]
      }
      customer_service_inspection_history: {
        Args: { p_target: string }
        Returns: {
          agent_name: string
          checklist_results: Json
          completion_percentage: number
          created_at: string
          deficiencies: string[]
          directory: string
          has_three_products: boolean
          id: string
          notes: string
          outcome: string
          published_products_count: number
          qualifying_products_count: number
        }[]
      }
      customer_service_log_contact: {
        Args: {
          p_channel: string
          p_customer_response?: string
          p_next_follow_up?: string
          p_note?: string
          p_outcome: string
          p_questions?: string
          p_subscription_interest?: string
          p_target: string
          p_template?: string
        }
        Returns: string
      }
      customer_service_my_escalations: {
        Args: Record<PropertyKey, never>
        Returns: {
          case_number: string
          category: string
          created_at: string
          description: string
          id: string
          priority: string
          resolution_notes: string
          resolved_at: string
          status: string
          target_name: string
          target_user_id: string
          title: string
          transaction_reference: string
        }[]
      }
      customer_service_my_follow_ups: {
        Args: { p_filter?: string }
        Returns: {
          created_at: string
          id: string
          is_due_today: boolean
          is_overdue: boolean
          preferred_time: string
          reason: string
          scheduled_at: string
          stage: string
          status: string
          target_location: string
          target_name: string
          target_phone: string
          target_slug: string
          target_store: string
          target_user_id: string
        }[]
      }
      customer_service_overview_metrics: {
        Args: Record<PropertyKey, never>
        Returns: {
          awaiting_first_contact: number
          awaiting_payment: number
          awaiting_review: number
          follow_ups_due_today: number
          incomplete_showrooms: number
          open_escalations: number
          overdue_follow_ups: number
          reviewed: number
          showrooms_completed: number
          subscription_interested: number
          successfully_contacted: number
          total_assigned_scope: number
          verified_paid_subscribers: number
        }[]
      }
      customer_service_raise_escalation: {
        Args: {
          p_category: string
          p_description: string
          p_evidence_urls?: string[]
          p_priority: string
          p_target: string
          p_title: string
          p_transaction_ref?: string
        }
        Returns: string
      }
      customer_service_record_feedback: {
        Args: {
          p_category: string
          p_feedback: string
          p_plan_objections?: string
          p_target: string
        }
        Returns: string
      }
      customer_service_record_inspection: {
        Args: {
          p_checklist_results: Json
          p_deficiencies: string[]
          p_notes?: string
          p_target: string
        }
        Returns: string
      }
      customer_service_schedule_follow_up: {
        Args: {
          p_preferred_time?: string
          p_reason: string
          p_scheduled_at: string
          p_stage?: string
          p_target: string
        }
        Returns: string
      }
      customer_service_update_status: {
        Args: {
          p_do_not_contact?: boolean
          p_interested_plan_id?: string
          p_interested_plan_name?: string
          p_notes?: string
          p_status: string
          p_target: string
        }
        Returns: undefined
      }
      debit_coins: {
        Args: {
          p_amount: number
          p_dest_account?: string
          p_idempotency_key: string
          p_metadata?: Json
          p_reference?: string
          p_type: string
          p_user_id: string
        }
        Returns: {
          amount: number
          beneficiary_user_id: string | null
          created_at: string
          id: string
          idempotency_key: string
          metadata: NonNullable<Json>
          reference: string | null
          reversal_of_transaction_id: string | null
          status: string
          transaction_type: string
          user_id: string
          wallet_id: string | null
        }
        SetofOptions: {
          from: "*"
          to: "coin_transactions"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      delete_listing_comment: { Args: { p_comment_id: string }; Returns: Json }
      derive_marketer_business_stage: {
        Args: {
          p_attribution_state: string
          p_has_paid_sub: boolean
          p_has_pending_payment: boolean
          p_is_verified: boolean
          p_m1_status: string
          p_m2_status: string
          p_m3_status: string
          p_qualifying_products: number
          p_seller_status: string
          p_verification_state: string
        }
        Returns: string
      }
      edit_listing_comment: {
        Args: { p_body: string; p_comment_id: string }
        Returns: Json
      }
      emit_user_notification: {
        Args: {
          p_action_url?: string
          p_actor_id?: string
          p_body: string
          p_category: string
          p_comment_id?: string
          p_idempotency_key?: string
          p_is_mandatory?: boolean
          p_listing_id?: string
          p_listing_type?: string
          p_metadata?: Json
          p_source_id?: string
          p_source_type?: string
          p_title: string
          p_type: string
          p_user_id: string
        }
        Returns: string
      }
      enqueue_geo_seo_refresh_signal: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      enqueue_seo_discovery_url: {
        Args: {
          p_entity_id: string
          p_entity_type: string
          p_event_type: string
          p_path: string
        }
        Returns: undefined
      }
      evaluate_product_onboarding_milestone: {
        Args: { p_seller_id: string }
        Returns: Json
      }
      evaluate_profile_completion_milestone: {
        Args: { p_user_id: string }
        Returns: Json
      }
      evaluate_subscription_confirmed_milestone: {
        Args: { p_subscription_id: string }
        Returns: Json
      }
      expand_search_query: { Args: { p_query: string }; Returns: string }
      expand_search_query_tsquery: {
        Args: { p_query: string }
        Returns: unknown
      }
      expire_due_coin_lots: { Args: { p_limit?: number }; Returns: Json }
      expire_due_coin_purchase_orders: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      expire_due_seller_subscriptions: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      extract_normalized_dimensions: {
        Args: { p_text: string }
        Returns: string
      }
      finalize_coin_subscription: {
        Args: { p_payment_submission_id?: string; p_reservation_id: string }
        Returns: Json
      }
      generate_unique_referral_code_string: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      generate_unique_storefront_slug: {
        Args: { p_exclude_seller?: string; p_name: string }
        Returns: string
      }
      geo_city_matches_target: {
        Args: {
          p_item_city_id: string
          p_item_city_name: string
          p_target_city: string
        }
        Returns: boolean
      }
      geo_list_cities: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_query?: string
          p_region_id: string
        }
        Returns: {
          aliases: string[]
          id: string
          is_approximate: boolean
          latitude: number
          longitude: number
          name: string
          population: number
          region_id: string
          subregion_id: string
        }[]
      }
      geo_list_countries: {
        Args: { p_limit?: number; p_offset?: number; p_query?: string }
        Returns: {
          code: string
          continent: string
          currency_code: string
          default_language: string
          dialing_code: string
          iso_alpha3: string
          iso_numeric: string
          latitude: number
          longitude: number
          name: string
        }[]
      }
      geo_list_localities: {
        Args: {
          p_city_id: string
          p_limit?: number
          p_offset?: number
          p_query?: string
        }
        Returns: {
          aliases: string[]
          city_id: string
          id: string
          latitude: number
          locality_type: string
          longitude: number
          name: string
        }[]
      }
      geo_list_regions: {
        Args: {
          p_country_code: string
          p_limit?: number
          p_offset?: number
          p_query?: string
        }
        Returns: {
          admin_label: string
          admin_level: number
          code: string
          country_code: string
          id: string
          latitude: number
          longitude: number
          name: string
        }[]
      }
      geo_nearest_city: {
        Args: { p_lat: number; p_lng: number; p_radius_km?: number }
        Returns: {
          country_code: string
          distance_km: number
          id: string
          latitude: number
          longitude: number
          name: string
          region_id: string
        }[]
      }
      geo_slugify: { Args: { p_text: string }; Returns: string }
      get_active_taxonomy_counts_v1: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_coin_emergency_flags: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_coin_payment_auto_approval_config: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_command_center_telemetry: { Args: { p_days?: number }; Returns: Json }
      get_discovery_feed_candidates_v2: {
        Args: {
          p_category?: string
          p_city?: string
          p_country_code?: string
          p_limit?: number
          p_mode?: string
          p_state?: string
          p_subcategory?: string
          p_viewer_city?: string
          p_viewer_country_code?: string
          p_viewer_lat?: number
          p_viewer_lng?: number
          p_viewer_state?: string
        }
        Returns: {
          amount: number
          category_id: string
          category_name: string
          category_slug: string
          city: string
          currency_code: string
          description: string
          distance_km: number
          entity_type: string
          id: string
          is_explicit_match: boolean
          is_starting_price: boolean
          last_discovery_refresh_at: string
          location_country: string
          location_precision: string
          location_tier: number
          price_unit: string
          primary_path: string
          published_at: string
          quality_score: number
          seller_avatar_path: string
          seller_id: string
          seller_name: string
          seller_plan_icon_key: string
          seller_plan_name: string
          seller_slug: string
          seller_verified: boolean
          slug: string
          state: string
          subcategory_id: string
          subcategory_name: string
          subcategory_slug: string
          title: string
        }[]
      }
      get_discovery_feed_candidates_v3: {
        Args: {
          p_category?: string
          p_city?: string
          p_country_code?: string
          p_limit?: number
          p_mode?: string
          p_state?: string
          p_subcategory?: string
          p_viewer_city?: string
          p_viewer_country_code?: string
          p_viewer_lat?: number
          p_viewer_lng?: number
          p_viewer_state?: string
        }
        Returns: Json
      }
      get_listing_comments: {
        Args: {
          p_entity_id: string
          p_entity_type: string
          p_limit?: number
          p_offset?: number
        }
        Returns: Json
      }
      get_listing_conversation_context: {
        Args: { p_entity_type: string; p_slug: string }
        Returns: Json
      }
      get_location_category_landing_v1: {
        Args: {
          p_category_slug?: string
          p_country_slug: string
          p_limit?: number
          p_location_slug?: string
          p_page?: number
          p_sub_slug?: string
        }
        Returns: Json
      }
      get_my_account_promotion: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_coin_admin_access: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_coin_eligibility: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_listing_promotions: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_marketer_access: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_marketer_business_detail: {
        Args: { p_business_attribution_id: string }
        Returns: Json
      }
      get_my_marketer_dashboard: {
        Args: { p_contract_id?: string }
        Returns: Json
      }
      get_my_notification_preferences: {
        Args: Record<PropertyKey, never>
        Returns: {
          business_enquiries_enabled: boolean
          comments_enabled: boolean
          created_at: string
          gifts_enabled: boolean
          interested_category_ids: string[]
          interested_niche_ids: string[]
          marketing_enabled: boolean
          orders_enabled: boolean
          preferred_city: string | null
          preferred_city_id: string | null
          preferred_country: string | null
          preferred_locality_id: string | null
          preferred_region: string | null
          preferred_region_id: string | null
          push_enabled: boolean
          referral_updates_enabled: boolean
          replies_enabled: boolean
          subscription_updates_enabled: boolean
          system_alerts_enabled: boolean
          updated_at: string
          user_id: string
        }
        SetofOptions: {
          from: "*"
          to: "notification_preferences"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      get_my_notifications: {
        Args: {
          p_category?: string
          p_limit?: number
          p_offset?: number
          p_unread_only?: boolean
        }
        Returns: Json
      }
      get_my_referral_dashboard: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_or_create_referral_identity: {
        Args: { p_user_id?: string }
        Returns: Json
      }
      get_or_create_wallet: {
        Args: { p_user_id: string }
        Returns: {
          balance: number
          billing_country_code: string | null
          billing_country_confirmed_at: string | null
          created_at: string
          freeze_reason: string | null
          frozen_at: string | null
          frozen_by: string | null
          id: string
          purchase_hold: boolean
          purchase_hold_at: string | null
          purchase_hold_reason: string | null
          reserved_balance: number
          seller_id: string | null
          status: string
          updated_at: string
          user_id: string
          wallet_type: string
        }
        SetofOptions: {
          from: "*"
          to: "wallets"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      get_payment_auto_approval_config: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_promotion_tuner_config: {
        Args: { p_country_code?: string }
        Returns: Json
      }
      get_public_feature_flags: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_seller_analytics: {
        Args: { p_days?: number; p_period?: string; p_seller_id: string }
        Returns: Json
      }
      get_seller_analytics_range: {
        Args: {
          p_end?: string
          p_period?: string
          p_seller_id: string
          p_start?: string
        }
        Returns: Json
      }
      get_seller_category_usage: {
        Args: { p_seller_id: string }
        Returns: Json
      }
      get_seller_enrichment_progress: {
        Args: { p_seller_id: string }
        Returns: Json
      }
      get_seller_refresh_policy: {
        Args: { p_seller_id: string }
        Returns: Json
      }
      get_seller_subcategory_usage: {
        Args: { p_seller_id: string }
        Returns: Json
      }
      get_seo_discovery_monitoring_summary: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_seo_discovery_queue_stats: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_sitemap_eligible_inventory_v1: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_support_case_conversation: {
        Args: { p_case_id: string; p_session_id?: string }
        Returns: Json
      }
      get_wallet_summary: { Args: { p_user_id: string }; Returns: Json }
      has_role: {
        Args: {
          _role: Database["public"]["Enums"]["app_role"]
          _user_id: string
        }
        Returns: boolean
      }
      increment_cart_item: {
        Args: { p_listing_id: string }
        Returns: {
          id: string
          quantity: number
        }[]
      }
      is_admin: { Args: Record<PropertyKey, never>; Returns: boolean }
      is_owner: { Args: Record<PropertyKey, never>; Returns: boolean }
      is_payment_reviewer: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      is_seller_discovery_eligible: {
        Args: { p_key?: string; p_seller_id: string }
        Returns: boolean
      }
      is_showroom_discovery_eligible: {
        Args: { p_seller_id: string }
        Returns: boolean
      }
      is_storefront_slug_established: {
        Args: { p_seller: string; p_slug: string }
        Returns: boolean
      }
      is_support_reader: { Args: Record<PropertyKey, never>; Returns: boolean }
      launch_coin_campaign: {
        Args: { p_budget_coins: number; p_quote_id: string; p_title?: string }
        Returns: Json
      }
      list_countries_v2: {
        Args: Record<PropertyKey, never>
        Returns: {
          code: string
          continent: string
          currency_code: string
          name: string
          phone_code: string
        }[]
      }
      list_customer_support_cases: {
        Args: { p_session_id?: string }
        Returns: Json
      }
      list_my_marketer_businesses: {
        Args: {
          p_contract_id?: string
          p_milestone_status?: string
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_sort?: string
          p_stage?: string
          p_subscription_status?: string
          p_verification_status?: string
        }
        Returns: Json
      }
      list_regions_v2: {
        Args: { p_country_code: string }
        Returns: {
          code: string
          country_code: string
          id: string
          name: string
        }[]
      }
      list_subregions_v2: {
        Args: { p_region_id: string }
        Returns: {
          code: string
          id: string
          latitude: number
          longitude: number
          name: string
          region_id: string
          type: string
        }[]
      }
      listing_is_public: { Args: { _listing: string }; Returns: boolean }
      log_search_event: {
        Args: {
          p_detected_intent?: string
          p_duration_ms?: number
          p_query_normalized?: string
          p_query_raw: string
          p_results_count?: number
          p_section_tab?: string
          p_selected_id?: string
          p_selected_type?: string
          p_user_city?: string
          p_user_country?: string
        }
        Returns: string
      }
      mark_all_notifications_read: {
        Args: { p_category?: string }
        Returns: Json
      }
      mark_coin_order_bank_verified: {
        Args: {
          p_bank_settlement_reference: string
          p_notes?: string
          p_order_id: string
          p_verification_source?: string
          p_verified_amount: number
          p_verified_currency: string
        }
        Returns: Json
      }
      mark_notification_read: {
        Args: { p_notification_id: string }
        Returns: Json
      }
      media_is_public: { Args: { _path: string }; Returns: boolean }
      media_reference_count: { Args: { _media: string }; Returns: number }
      my_customer_service_assignment: {
        Args: Record<PropertyKey, never>
        Returns: {
          city_names: string[]
          country_codes: string[]
          is_agent: boolean
          region_names: string[]
        }[]
      }
      my_customer_service_identity: {
        Args: Record<PropertyKey, never>
        Returns: {
          customer_service_display_name: string
          is_agent: boolean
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
      normalize_state_key: { Args: { p_state: string }; Returns: string }
      normalize_taxonomy_alias_term: {
        Args: { p_term: string }
        Returns: string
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
      pause_account_promotion: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      pause_listing_promotion: {
        Args: { p_promotion_id: string }
        Returns: Json
      }
      process_coin_event_outbox: {
        Args: { p_batch_size?: number }
        Returns: Json
      }
      process_coin_order_slas: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      process_due_coin_auto_approvals: {
        Args: { p_batch_size?: number }
        Returns: Json
      }
      process_due_listing_refreshes: {
        Args: { p_batch_size?: number }
        Returns: Json
      }
      process_due_payment_auto_approvals: {
        Args: { p_batch_size?: number }
        Returns: number
      }
      process_milestone_rewards: {
        Args: { p_milestone_id: string }
        Returns: Json
      }
      process_pending_geo_seo_refresh: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      process_pending_referral_rewards: {
        Args: { p_batch_size?: number }
        Returns: Json
      }
      product_like_count: { Args: { p_listing: string }; Returns: number }
      public_active_seller_plan_marks: {
        Args: { p_seller_ids: string[] }
        Returns: {
          icon_key: string
          plan_name: string
          seller_id: string
        }[]
      }
      queue_missing_indexnow_urls: { Args: { p_limit?: number }; Returns: Json }
      recalculate_seller_refresh_schedules: {
        Args: { p_seller_id: string }
        Returns: undefined
      }
      recommend_listings: {
        Args: { p_city?: string; p_limit?: number; p_listing?: string }
        Returns: {
          listing_id: string
          score: number
        }[]
      }
      reconcile_seller_quota_states: {
        Args: { p_seller_id: string }
        Returns: Json
      }
      reconcile_wallet: { Args: { p_user_id: string }; Returns: Json }
      record_marketer_link_visit: {
        Args: {
          p_code: string
          p_landing_path?: string
          p_session_key?: string
        }
        Returns: Json
      }
      record_marketplace_event: {
        Args: {
          p_entity_id?: string
          p_entity_type: string
          p_event_type: string
          p_metadata?: Json
          p_rank_position?: number
          p_referrer_source?: string
          p_search_event_id?: string
          p_seller_id?: string
          p_session_id?: string
          p_source_component?: string
        }
        Returns: Json
      }
      record_qualifying_promotion_click: {
        Args: {
          p_click_kind?: string
          p_idempotency_key?: string
          p_is_bot?: boolean
          p_listing_id?: string
          p_service_id?: string
          p_session_id?: string
        }
        Returns: Json
      }
      record_referral_link_visit: {
        Args: {
          p_code: string
          p_device_signal?: string
          p_landing_path?: string
          p_session_id: string
        }
        Returns: Json
      }
      record_referral_milestone: {
        Args: {
          p_evidence?: Json
          p_milestone_key: string
          p_progress_count?: number
          p_qualifying_entity_id?: string
          p_referred_user_id: string
          p_threshold_count?: number
        }
        Returns: {
          attribution_id: string | null
          completed_at: string | null
          created_at: string
          evaluated_at: string
          evidence: NonNullable<Json>
          id: string
          milestone_key: string
          progress_count: number
          qualifying_entity_id: string | null
          referred_user_id: string
          seller_id: string | null
          status: string
          threshold_count: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "referral_milestones"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      refresh_geo_seo_landing_stats: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      release_coin_reservation: {
        Args: { p_reason?: string; p_reservation_id: string }
        Returns: Json
      }
      release_expired_coin_reservations: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      rename_storefront_slug_with_redirect: {
        Args: {
          p_force_established?: boolean
          p_new_slug_source: string
          p_seller: string
        }
        Returns: Json
      }
      report_listing_comment: {
        Args: {
          p_comment_id: string
          p_details?: string
          p_reason_category: string
        }
        Returns: Json
      }
      report_seo_discovery_batch: {
        Args: { p_results: Json }
        Returns: undefined
      }
      request_marketer_payout: {
        Args: { p_currency_code?: string; p_marketer_note?: string }
        Returns: Json
      }
      request_my_listing_refresh: {
        Args: { p_item_id: string; p_item_kind: string }
        Returns: Json
      }
      requeue_pending_welcome_push_for_user: {
        Args: { p_user_id: string }
        Returns: number
      }
      reserve_coins: {
        Args: {
          p_coin_amount: number
          p_currency?: string
          p_fiat_value: number
          p_idempotency_key?: string
          p_payment_mode?: string
          p_plan_id: string
          p_remaining_cash?: number
          p_seller_id: string
          p_user_id: string
        }
        Returns: {
          coin_amount: number
          coin_value_amount: number
          created_at: string
          currency_code: string
          expires_at: string
          id: string
          idempotency_key: string | null
          payment_mode: string
          payment_submission_id: string | null
          plan_id: string
          remaining_cash_amount: number
          seller_id: string
          status: string
          transaction_id: string | null
          updated_at: string
          user_id: string
        }
        SetofOptions: {
          from: "*"
          to: "subscription_coin_reservations"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      resolve_canonical_location_v1: {
        Args: {
          p_country_code?: string
          p_country_slug?: string
          p_entity_type?: string
          p_location_slug?: string
          p_query?: string
        }
        Returns: {
          aliases: string[]
          city_id: string
          city_name: string
          city_slug: string
          country_code: string
          country_name: string
          country_slug: string
          display_label: string
          entity_id: string
          entity_type: string
          latitude: number
          locality_id: string
          locality_name: string
          locality_slug: string
          location_precision: string
          longitude: number
          metro_city_id: string
          metro_city_name: string
          metro_city_slug: string
          region_id: string
          region_name: string
          region_slug: string
        }[]
      }
      resolve_catalogue_entity_aliases: {
        Args: {
          p_catalogue_family_id: string
          p_category_id: string
          p_subcategory_id: string
        }
        Returns: string
      }
      resolve_edge_location_v1: {
        Args: {
          p_city_name?: string
          p_country_code?: string
          p_lat?: number
          p_lng?: number
          p_region_name?: string
        }
        Returns: {
          aliases: string[]
          city_id: string
          city_name: string
          city_slug: string
          country_code: string
          country_name: string
          country_slug: string
          display_label: string
          entity_id: string
          entity_type: string
          latitude: number
          locality_id: string
          locality_name: string
          locality_slug: string
          location_precision: string
          longitude: number
          metro_city_id: string
          metro_city_name: string
          metro_city_slug: string
          region_id: string
          region_name: string
          region_slug: string
        }[]
      }
      resolve_entity_seo_state: {
        Args: { p_entity_id: string; p_entity_type: string }
        Returns: Json
      }
      resolve_location_query_v2: { Args: { p_query: string }; Returns: Json }
      resolve_public_url_lifecycle: {
        Args: { p_entity_type: string; p_slug: string }
        Returns: Json
      }
      resolve_search_location_context_v1: {
        Args: { p_query: string }
        Returns: Json
      }
      resume_account_promotion: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      retry_failed_seo_discovery_events: {
        Args: { p_event_id?: string; p_limit?: number }
        Returns: number
      }
      review_verification: {
        Args: { p_decision: string; p_reason: string; p_request: string }
        Returns: undefined
      }
      run_coin_auto_approval_worker: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      run_payment_auto_approval_worker: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      run_seo_reconciliation_snapshot: {
        Args: { p_run_source?: string }
        Returns: Json
      }
      save_and_activate_account_promotion: {
        Args: { p_country_code?: string; p_tuner_step_order: number }
        Returns: Json
      }
      save_listing_promotion_config: {
        Args: {
          p_country_code?: string
          p_listing_id: string
          p_service_id?: string
          p_tuner_step_order: number
        }
        Returns: Json
      }
      save_listing_with_attributes: {
        Args: { p_attributes?: Json; p_listing_id: string; p_payload: Json }
        Returns: Json
      }
      save_seller_confirmed_pin_v1: {
        Args: {
          p_clear?: boolean
          p_latitude: number
          p_longitude: number
          p_precision?: string
        }
        Returns: Json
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
      search_listings_active: {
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
      search_location_feed_nearby_v3: {
        Args: {
          p_category?: string
          p_city?: string
          p_country_code?: string
          p_limit?: number
          p_max_lat?: number
          p_max_lng?: number
          p_min_lat?: number
          p_min_lng?: number
          p_offset?: number
          p_query?: string
          p_radius_km?: number
          p_state?: string
          p_viewer_lat?: number
          p_viewer_lng?: number
        }
        Returns: {
          amount: number
          city: string
          currency_code: string
          description: string
          distance_km: number
          entity_type: string
          id: string
          is_starting_price: boolean
          lat: number
          lng: number
          location_precision: string
          price_unit: string
          primary_media_path: string
          score: number
          seller_name: string
          seller_slug: string
          seller_verified: boolean
          slug: string
          state: string
          title: string
          total_count: number
        }[]
      }
      search_location_feed_v2: {
        Args: {
          p_category?: string
          p_city?: string
          p_country_code?: string
          p_limit?: number
          p_max_lat?: number
          p_max_lng?: number
          p_min_lat?: number
          p_min_lng?: number
          p_offset?: number
          p_query?: string
          p_state?: string
        }
        Returns: {
          amount: number
          city: string
          currency_code: string
          description: string
          entity_type: string
          id: string
          is_starting_price: boolean
          lat: number
          lng: number
          location_precision: string
          price_unit: string
          primary_media_path: string
          score: number
          seller_name: string
          seller_slug: string
          seller_verified: boolean
          slug: string
          state: string
          title: string
          total_count: number
        }[]
      }
      search_locations_v2: {
        Args: {
          p_country_code?: string
          p_limit?: number
          p_query: string
          p_region_id?: string
        }
        Returns: {
          country_code: string
          country_name: string
          display_name: string
          id: string
          is_approximate: boolean
          latitude: number
          location_type: string
          longitude: number
          name: string
          region_id: string
          region_name: string
          subregion_id: string
          subregion_name: string
        }[]
      }
      search_products_v2: {
        Args: {
          p_category?: string
          p_city?: string
          p_country_code?: string
          p_expand_global?: boolean
          p_limit?: number
          p_max_price?: number
          p_min_price?: number
          p_offset?: number
          p_query?: string
          p_state?: string
          p_subcategory?: string
          p_user_lat?: number
          p_user_lng?: number
          p_viewer_city?: string
          p_viewer_country_code?: string
          p_viewer_state?: string
        }
        Returns: {
          amount: number
          category_name: string
          category_slug: string
          city: string
          currency_code: string
          distance_km: number
          id: string
          is_expanded_scope: boolean
          is_starting_price: boolean
          location_country: string
          location_precision: string
          location_tier: number
          match_reason: string
          price_unit: string
          primary_path: string
          score: number
          seller_name: string
          seller_slug: string
          seller_verified: boolean
          slug: string
          state: string
          subcategory_name: string
          subcategory_slug: string
          title: string
          total_count: number
        }[]
      }
      search_providers_v2: {
        Args: {
          p_city?: string
          p_country_code?: string
          p_expand_global?: boolean
          p_limit?: number
          p_offset?: number
          p_query?: string
          p_state?: string
          p_user_lat?: number
          p_user_lng?: number
          p_viewer_city?: string
          p_viewer_country_code?: string
          p_viewer_state?: string
        }
        Returns: {
          active_services_count: number
          avatar_path: string
          bio: string
          city: string
          country_code: string
          display_name: string
          distance_km: number
          is_expanded_scope: boolean
          is_verified: boolean
          location_precision: string
          location_tier: number
          match_reason: string
          sample_service_titles: string[]
          score: number
          seller_id: string
          slug: string
          state: string
          tagline: string
          total_count: number
        }[]
      }
      search_services_v2: {
        Args: {
          p_category?: string
          p_city?: string
          p_country_code?: string
          p_expand_global?: boolean
          p_limit?: number
          p_offset?: number
          p_query?: string
          p_state?: string
          p_subcategory?: string
          p_user_lat?: number
          p_user_lng?: number
          p_viewer_city?: string
          p_viewer_country_code?: string
          p_viewer_state?: string
        }
        Returns: {
          amount: number
          category_name: string
          category_slug: string
          city: string
          country_code: string
          currency_code: string
          description: string
          distance_km: number
          id: string
          is_expanded_scope: boolean
          is_starting_price: boolean
          location_precision: string
          location_tier: number
          match_reason: string
          media_path: string
          price_unit: string
          score: number
          seller_name: string
          seller_slug: string
          seller_verified: boolean
          slug: string
          state: string
          title: string
          total_count: number
        }[]
      }
      search_showrooms_v2: {
        Args: {
          p_city?: string
          p_country_code?: string
          p_expand_global?: boolean
          p_limit?: number
          p_offset?: number
          p_query?: string
          p_state?: string
          p_user_lat?: number
          p_user_lng?: number
          p_viewer_city?: string
          p_viewer_country_code?: string
          p_viewer_state?: string
        }
        Returns: {
          active_listings_count: number
          avatar_path: string
          bio: string
          city: string
          country_code: string
          cover_path: string
          display_name: string
          distance_km: number
          is_expanded_scope: boolean
          is_verified: boolean
          location_precision: string
          location_tier: number
          match_reason: string
          sample_categories: string[]
          score: number
          seller_id: string
          slug: string
          state: string
          storefront_id: string
          tagline: string
          total_count: number
        }[]
      }
      seller_entitlement: {
        Args: { _key?: string; _seller?: string; _seller_id?: string }
        Returns: number
      }
      seller_is_public: { Args: { _seller: string }; Returns: boolean }
      seller_refresh_interval_hours: {
        Args: { _seller: string }
        Returns: number
      }
      send_comment_coin_gift: {
        Args: {
          p_coin_amount: number
          p_comment_id: string
          p_idempotency_key: string
          p_note?: string
        }
        Returns: Json
      }
      send_seller_coin_gift: {
        Args: {
          p_coin_amount: number
          p_entity_id: string
          p_entity_type: string
          p_idempotency_key: string
          p_note?: string
        }
        Returns: Json
      }
      set_coin_payment_auto_approval_config: {
        Args: {
          p_duration_seconds?: number
          p_enabled: boolean
          p_hours?: number
          p_minutes?: number
          p_seconds?: number
        }
        Returns: Json
      }
      set_payment_auto_approval_config: {
        Args: {
          p_duration_seconds: number
          p_enabled: boolean
          p_hours?: number
          p_minutes?: number
          p_seconds?: number
        }
        Returns: Json
      }
      settle_referral_reward: {
        Args: { p_reward_id: string }
        Returns: {
          attribution_id: string | null
          coin_amount: number
          created_at: string
          id: string
          idempotency_key: string
          is_legacy_frozen: boolean
          last_error: string | null
          metadata: NonNullable<Json>
          milestone_id: string
          milestone_key: string
          recipient_role: string
          recipient_user_id: string
          referred_user_id: string
          reversal_reason: string | null
          reversal_transaction_id: string | null
          reversed_at: string | null
          reversed_by: string | null
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          rule_id: string | null
          rule_key_snapshot: string
          rule_snapshot: NonNullable<Json>
          rule_version_snapshot: number
          settled_at: string | null
          status: string
          updated_at: string
          wallet_transaction_id: string | null
        }
        SetofOptions: {
          from: "*"
          to: "referral_rewards"
          isOneToOne: true
          isSetofReturn: false
        }
      }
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
      spend_coins_for_activity: {
        Args: {
          p_activity_key: string
          p_metadata?: Json
          p_target_id?: string
          p_user_id: string
        }
        Returns: Json
      }
      submit_coin_purchase_proof: {
        Args: {
          p_customer_narration?: string
          p_order_id: string
          p_proof_media_id: string
        }
        Returns: Json
      }
      sync_seo_url_discovery_ledger: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      toggle_listing_like: {
        Args: { p_desired?: boolean; p_listing: string }
        Returns: Json
      }
      triage_seo_discovery_outbox: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      update_ledger_bing_inspections: {
        Args: { p_items: Json }
        Returns: number
      }
      update_my_marketer_payout_details: {
        Args: {
          p_account_name: string
          p_account_number: string
          p_bank_name: string
          p_payout_method: string
          p_preferred_currency?: string
        }
        Returns: Json
      }
      update_notification_preferences: {
        Args: {
          p_comments_enabled?: boolean
          p_gifts_enabled?: boolean
          p_referral_updates_enabled?: boolean
          p_replies_enabled?: boolean
          p_system_alerts_enabled?: boolean
        }
        Returns: {
          business_enquiries_enabled: boolean
          comments_enabled: boolean
          created_at: string
          gifts_enabled: boolean
          interested_category_ids: string[]
          interested_niche_ids: string[]
          marketing_enabled: boolean
          orders_enabled: boolean
          preferred_city: string | null
          preferred_city_id: string | null
          preferred_country: string | null
          preferred_locality_id: string | null
          preferred_region: string | null
          preferred_region_id: string | null
          push_enabled: boolean
          referral_updates_enabled: boolean
          replies_enabled: boolean
          subscription_updates_enabled: boolean
          system_alerts_enabled: boolean
          updated_at: string
          user_id: string
        }
        SetofOptions: {
          from: "*"
          to: "notification_preferences"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      update_showroom_profile: {
        Args: {
          p_adapt_slug?: boolean
          p_bio: string
          p_call_phone?: string
          p_city?: string
          p_country: string
          p_name: string
          p_region?: string
          p_seller: string
          p_social_platform?: string
          p_social_url?: string
          p_website_url?: string
          p_whatsapp: string
        }
        Returns: Json
      }
      update_support_case_preference: {
        Args: {
          p_callback_context?: string
          p_callback_name?: string
          p_callback_phone?: string
          p_case_id: string
          p_method: string
          p_session_id?: string
        }
        Returns: Json
      }
      validate_attribute_value: {
        Args: {
          a: Omit<
            Database["public"]["Tables"]["attribute_definitions"]["Row"],
            Database["public"]["Tables"]["attribute_definitions"]["ComputedFields"]
          >
          v_bool: boolean
          v_number: number
          v_text: string
        }
        Returns: undefined
      }
      validate_marketer_code: { Args: { p_code: string }; Returns: Json }
      validate_referral_code: { Args: { p_code: string }; Returns: Json }
      validate_signup_code: { Args: { p_code: string }; Returns: Json }
      verify_and_credit_purchase_order: {
        Args: {
          p_bank_settlement_reference: string
          p_is_system?: boolean
          p_order_id: string
          p_verification_notes?: string
          p_verified_amount: number
          p_verified_currency: string
        }
        Returns: Json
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
        | "awaiting_approval"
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
        "awaiting_approval",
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
