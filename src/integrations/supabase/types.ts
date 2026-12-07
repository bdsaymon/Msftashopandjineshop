export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

type DbTable<Row, Insert, Update = Partial<Insert>> = {
  Row: Row
  Insert: Insert
  Update: Update
  Relationships: []
}

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.15"
  }
  public: {
    Tables: {
      activity_log: {
        Row: {
          action: string
          created_at: string
          entity: string | null
          entity_id: string | null
          id: string
          meta: Json
          user_id: string | null
        }
        Insert: {
          action: string
          created_at?: string
          entity?: string | null
          entity_id?: string | null
          id?: string
          meta?: Json
          user_id?: string | null
        }
        Update: {
          action?: string
          created_at?: string
          entity?: string | null
          entity_id?: string | null
          id?: string
          meta?: Json
          user_id?: string | null
        }
        Relationships: []
      }
      admin_access: {
        Row: {
          created_at: string
          email: string
          note: string | null
          user_id: string
        }
        Insert: {
          created_at?: string
          email: string
          note?: string | null
          user_id: string
        }
        Update: {
          created_at?: string
          email?: string
          note?: string | null
          user_id?: string
        }
        Relationships: []
      }
      admin_assistant_audit: {
        Row: {
          actor_email: string | null
          actor_id: string | null
          args: Json
          confirmed: boolean
          created_at: string
          destructive: boolean
          error: string | null
          id: string
          success: boolean
          summary: string
          tool_name: string
          verification: Json | null
          verified: boolean | null
        }
        Insert: {
          actor_email?: string | null
          actor_id?: string | null
          args?: Json
          confirmed?: boolean
          created_at?: string
          destructive?: boolean
          error?: string | null
          id?: string
          success?: boolean
          summary: string
          tool_name: string
          verification?: Json | null
          verified?: boolean | null
        }
        Update: {
          actor_email?: string | null
          actor_id?: string | null
          args?: Json
          confirmed?: boolean
          created_at?: string
          destructive?: boolean
          error?: string | null
          id?: string
          success?: boolean
          summary?: string
          tool_name?: string
          verification?: Json | null
          verified?: boolean | null
        }
        Relationships: []
      }
      admin_login_attempts: {
        Row: {
          created_at: string
          device_id: string
          email: string | null
          id: number
          ip: string | null
          ok: boolean
        }
        Insert: {
          created_at?: string
          device_id: string
          email?: string | null
          id?: number
          ip?: string | null
          ok?: boolean
        }
        Update: {
          created_at?: string
          device_id?: string
          email?: string | null
          id?: number
          ip?: string | null
          ok?: boolean
        }
        Relationships: []
      }
      admin_mode_attempts: {
        Row: {
          actor_id: string | null
          created_at: string
          id: number
          identifier: string
          ok: boolean
          reason: string | null
        }
        Insert: {
          actor_id?: string | null
          created_at?: string
          id?: number
          identifier: string
          ok?: boolean
          reason?: string | null
        }
        Update: {
          actor_id?: string | null
          created_at?: string
          id?: number
          identifier?: string
          ok?: boolean
          reason?: string | null
        }
        Relationships: []
      }
      admin_settings: {
        Row: {
          key: string
          updated_at: string
          value: Json
        }
        Insert: {
          key: string
          updated_at?: string
          value?: Json
        }
        Update: {
          key?: string
          updated_at?: string
          value?: Json
        }
        Relationships: []
      }
      ai_api_keys: {
        Row: {
          active_model: string | null
          api_key: string
          base_url: string | null
          chain_status: string
          cooldown_until: string | null
          created_at: string
          default_model: string | null
          discovered_models: Json
          id: string
          is_active: boolean
          label: string
          last_checked_at: string | null
          last_error: string | null
          last_ok_at: string | null
          last_ok_model: string | null
          priority: number
          provider_kind: string
          updated_at: string
          use_for_site: boolean
          user_id: string
        }
        Insert: {
          active_model?: string | null
          api_key: string
          base_url?: string | null
          chain_status?: string
          cooldown_until?: string | null
          created_at?: string
          default_model?: string | null
          discovered_models?: Json
          id?: string
          is_active?: boolean
          label: string
          last_checked_at?: string | null
          last_error?: string | null
          last_ok_at?: string | null
          last_ok_model?: string | null
          priority?: number
          provider_kind: string
          updated_at?: string
          use_for_site?: boolean
          user_id: string
        }
        Update: {
          active_model?: string | null
          api_key?: string
          base_url?: string | null
          chain_status?: string
          cooldown_until?: string | null
          created_at?: string
          default_model?: string | null
          discovered_models?: Json
          id?: string
          is_active?: boolean
          label?: string
          last_checked_at?: string | null
          last_error?: string | null
          last_ok_at?: string | null
          last_ok_model?: string | null
          priority?: number
          provider_kind?: string
          updated_at?: string
          use_for_site?: boolean
          user_id?: string
        }
        Relationships: []
      }
      ai_knowledge_docs: {
        Row: {
          char_count: number
          content: string
          created_at: string
          file_name: string | null
          id: string
          is_active: boolean
          mime_type: string | null
          title: string
          updated_at: string
        }
        Insert: {
          char_count?: number
          content?: string
          created_at?: string
          file_name?: string | null
          id?: string
          is_active?: boolean
          mime_type?: string | null
          title: string
          updated_at?: string
        }
        Update: {
          char_count?: number
          content?: string
          created_at?: string
          file_name?: string | null
          id?: string
          is_active?: boolean
          mime_type?: string | null
          title?: string
          updated_at?: string
        }
        Relationships: []
      }
      ai_permission_audit: {
        Row: {
          action: string
          actor_email: string | null
          actor_id: string | null
          after_value: Json | null
          before_value: Json | null
          created_at: string
          id: string
          permission_key: string
        }
        Insert: {
          action: string
          actor_email?: string | null
          actor_id?: string | null
          after_value?: Json | null
          before_value?: Json | null
          created_at?: string
          id?: string
          permission_key: string
        }
        Update: {
          action?: string
          actor_email?: string | null
          actor_id?: string | null
          after_value?: Json | null
          before_value?: Json | null
          created_at?: string
          id?: string
          permission_key?: string
        }
        Relationships: []
      }
      ai_permissions: {
        Row: {
          category: string
          description: string | null
          enabled: boolean
          key: string
          label_bn: string
          label_en: string
          requires_confirmation: boolean
          risk: string
          updated_at: string
          updated_by: string | null
        }
        Insert: {
          category: string
          description?: string | null
          enabled?: boolean
          key: string
          label_bn: string
          label_en: string
          requires_confirmation?: boolean
          risk?: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          category?: string
          description?: string | null
          enabled?: boolean
          key?: string
          label_bn?: string
          label_en?: string
          requires_confirmation?: boolean
          risk?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: []
      }
      app_config: {
        Row: {
          is_public: boolean
          key: string
          updated_at: string
          value: Json
        }
        Insert: {
          is_public?: boolean
          key: string
          updated_at?: string
          value?: Json
        }
        Update: {
          is_public?: boolean
          key?: string
          updated_at?: string
          value?: Json
        }
        Relationships: []
      }
      app_settings: {
        Row: {
          key: string
          updated_at: string
          value: number
        }
        Insert: {
          key: string
          updated_at?: string
          value?: number
        }
        Update: {
          key?: string
          updated_at?: string
          value?: number
        }
        Relationships: []
      }
      categories: {
        Row: {
          created_at: string
          id: string
          name: string
          slug: string
          sort_order: number
          status: string
          subtitle: string | null
          title: string | null
          updated_at: string
        }
        Insert: {
          created_at?: string
          id?: string
          name: string
          slug: string
          sort_order?: number
          status?: string
          subtitle?: string | null
          title?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: string
          name?: string
          slug?: string
          sort_order?: number
          status?: string
          subtitle?: string | null
          title?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      chat_uploads: {
        Row: {
          bucket: string
          created_at: string
          expires_at: string
          id: string
          mime: string | null
          path: string
          user_id: string
        }
        Insert: {
          bucket?: string
          created_at?: string
          expires_at?: string
          id?: string
          mime?: string | null
          path: string
          user_id: string
        }
        Update: {
          bucket?: string
          created_at?: string
          expires_at?: string
          id?: string
          mime?: string | null
          path?: string
          user_id?: string
        }
        Relationships: []
      }
      db_shards: {
        Row: {
          anon_key: string
          byte_count: number
          created_at: string
          id: string
          is_active: boolean
          is_full: boolean
          is_primary: boolean
          last_checked_at: string | null
          max_bytes: number
          max_rows: number
          name: string
          notes: string | null
          priority: number
          row_count: number
          service_key: string
          supabase_url: string
          updated_at: string
          usage_percent: number
        }
        Insert: {
          anon_key: string
          byte_count?: number
          created_at?: string
          id?: string
          is_active?: boolean
          is_full?: boolean
          is_primary?: boolean
          last_checked_at?: string | null
          max_bytes?: number
          max_rows?: number
          name: string
          notes?: string | null
          priority?: number
          row_count?: number
          service_key: string
          supabase_url: string
          updated_at?: string
          usage_percent?: number
        }
        Update: {
          anon_key?: string
          byte_count?: number
          created_at?: string
          id?: string
          is_active?: boolean
          is_full?: boolean
          is_primary?: boolean
          last_checked_at?: string | null
          max_bytes?: number
          max_rows?: number
          name?: string
          notes?: string | null
          priority?: number
          row_count?: number
          service_key?: string
          supabase_url?: string
          updated_at?: string
          usage_percent?: number
        }
        Relationships: []
      }
      device_bans: {
        Row: {
          banned_until: string
          created_at: string
          device_id: string
          id: number
          reason: string | null
        }
        Insert: {
          banned_until: string
          created_at?: string
          device_id: string
          id?: number
          reason?: string | null
        }
        Update: {
          banned_until?: string
          created_at?: string
          device_id?: string
          id?: number
          reason?: string | null
        }
        Relationships: []
      }
      notices: {
        Row: {
          body: string | null
          created_at: string
          id: string
          priority: string
          status: string
          title: string
          updated_at: string
        }
        Insert: {
          body?: string | null
          created_at?: string
          id?: string
          priority?: string
          status?: string
          title: string
          updated_at?: string
        }
        Update: {
          body?: string | null
          created_at?: string
          id?: string
          priority?: string
          status?: string
          title?: string
          updated_at?: string
        }
        Relationships: []
      }
      notifications: {
        Row: {
          created_at: string
          id: string
          message: string
          read: boolean
          reference_id: string | null
          title: string
          type: string
          user_id: string
        }
        Insert: {
          created_at?: string
          id?: string
          message: string
          read?: boolean
          reference_id?: string | null
          title: string
          type?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          message?: string
          read?: boolean
          reference_id?: string | null
          title?: string
          type?: string
          user_id?: string
        }
        Relationships: []
      }
      offer_types: {
        Row: {
          created_at: string
          id: string
          name: string
          sort_order: number
          status: string
          tiers: number
          updated_at: string
        }
        Insert: {
          created_at?: string
          id?: string
          name: string
          sort_order?: number
          status?: string
          tiers?: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: string
          name?: string
          sort_order?: number
          status?: string
          tiers?: number
          updated_at?: string
        }
        Relationships: []
      }
      offers: {
        Row: {
          created_at: string
          discount: string
          expires: string | null
          id: string
          product_id: string | null
          status: string
          title: string
          type: string
          updated_at: string
        }
        Insert: {
          created_at?: string
          discount?: string
          expires?: string | null
          id?: string
          product_id?: string | null
          status?: string
          title: string
          type?: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          discount?: string
          expires?: string | null
          id?: string
          product_id?: string | null
          status?: string
          title?: string
          type?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "offers_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
        ]
      }
      orders: {
        Row: {
          account_link: string
          coupon_code: string | null
          coupon_discount: number
          created_at: string
          delivery_payload: Json | null
          external_ref: string | null
          id: string
          package_label: string
          partner_id: string | null
          payment_method: string
          payment_status: string
          price: number
          product_name: string
          product_slug: string
          redeem_code: string | null
          redeem_discount: number
          status: string
          trx_key: string | null
          user_id: string | null
          verified_at: string | null
        }
        Insert: {
          account_link: string
          coupon_code?: string | null
          coupon_discount?: number
          created_at?: string
          delivery_payload?: Json | null
          external_ref?: string | null
          id?: string
          package_label: string
          partner_id?: string | null
          payment_method?: string
          payment_status?: string
          price: number
          product_name: string
          product_slug: string
          redeem_code?: string | null
          redeem_discount?: number
          status?: string
          trx_key?: string | null
          user_id?: string | null
          verified_at?: string | null
        }
        Update: {
          account_link?: string
          coupon_code?: string | null
          coupon_discount?: number
          created_at?: string
          delivery_payload?: Json | null
          external_ref?: string | null
          id?: string
          package_label?: string
          partner_id?: string | null
          payment_method?: string
          payment_status?: string
          price?: number
          product_name?: string
          product_slug?: string
          redeem_code?: string | null
          redeem_discount?: number
          status?: string
          trx_key?: string | null
          user_id?: string | null
          verified_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "orders_partner_id_fkey"
            columns: ["partner_id"]
            isOneToOne: false
            referencedRelation: "partners"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "orders_user_id_profiles_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      partner_api_logs: {
        Row: {
          api_key_prefix: string | null
          created_at: string
          error: string | null
          id: number
          ip: string | null
          method: string
          partner_id: string | null
          path: string
          response_ms: number
          status_code: number
        }
        Insert: {
          api_key_prefix?: string | null
          created_at?: string
          error?: string | null
          id?: number
          ip?: string | null
          method: string
          partner_id?: string | null
          path: string
          response_ms?: number
          status_code: number
        }
        Update: {
          api_key_prefix?: string | null
          created_at?: string
          error?: string | null
          id?: number
          ip?: string | null
          method?: string
          partner_id?: string | null
          path?: string
          response_ms?: number
          status_code?: number
        }
        Relationships: [
          {
            foreignKeyName: "partner_api_logs_partner_id_fkey"
            columns: ["partner_id"]
            isOneToOne: false
            referencedRelation: "partners"
            referencedColumns: ["id"]
          },
        ]
      }
      partner_wallet_transactions: {
        Row: {
          amount: number
          balance_after: number
          created_at: string
          id: string
          kind: string
          note: string | null
          partner_id: string
          reference: string | null
        }
        Insert: {
          amount: number
          balance_after?: number
          created_at?: string
          id?: string
          kind?: string
          note?: string | null
          partner_id: string
          reference?: string | null
        }
        Update: {
          amount?: number
          balance_after?: number
          created_at?: string
          id?: string
          kind?: string
          note?: string | null
          partner_id?: string
          reference?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "partner_wallet_transactions_partner_id_fkey"
            columns: ["partner_id"]
            isOneToOne: false
            referencedRelation: "partners"
            referencedColumns: ["id"]
          },
        ]
      }
      partner_webhook_deliveries: {
        Row: {
          attempts: number
          created_at: string
          delivered_at: string | null
          event: string
          id: string
          last_error: string | null
          next_retry_at: string | null
          order_id: string | null
          partner_id: string
          payload: Json
          response_code: number | null
          status: string
          updated_at: string
          url: string
        }
        Insert: {
          attempts?: number
          created_at?: string
          delivered_at?: string | null
          event: string
          id?: string
          last_error?: string | null
          next_retry_at?: string | null
          order_id?: string | null
          partner_id: string
          payload?: Json
          response_code?: number | null
          status?: string
          updated_at?: string
          url: string
        }
        Update: {
          attempts?: number
          created_at?: string
          delivered_at?: string | null
          event?: string
          id?: string
          last_error?: string | null
          next_retry_at?: string | null
          order_id?: string | null
          partner_id?: string
          payload?: Json
          response_code?: number | null
          status?: string
          updated_at?: string
          url?: string
        }
        Relationships: [
          {
            foreignKeyName: "partner_webhook_deliveries_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "partner_webhook_deliveries_partner_id_fkey"
            columns: ["partner_id"]
            isOneToOne: false
            referencedRelation: "partners"
            referencedColumns: ["id"]
          },
        ]
      }
      partners: {
        Row: {
          api_key: string
          api_secret: string
          avg_response_ms: number
          can_read: boolean
          can_write: boolean
          contact_email: string | null
          created_at: string
          error_count: number
          id: string
          is_enabled: boolean
          last_error: string | null
          last_error_at: string | null
          last_request_at: string | null
          name: string
          notes: string | null
          rate_limit_per_min: number
          request_count: number
          scopes: Json
          subscription_expires_at: string | null
          subscription_plan: string
          updated_at: string
          wallet_balance: number
          webhook_url: string | null
          website_url: string | null
        }
        Insert: {
          api_key: string
          api_secret: string
          avg_response_ms?: number
          can_read?: boolean
          can_write?: boolean
          contact_email?: string | null
          created_at?: string
          error_count?: number
          id?: string
          is_enabled?: boolean
          last_error?: string | null
          last_error_at?: string | null
          last_request_at?: string | null
          name: string
          notes?: string | null
          rate_limit_per_min?: number
          request_count?: number
          scopes?: Json
          subscription_expires_at?: string | null
          subscription_plan?: string
          updated_at?: string
          wallet_balance?: number
          webhook_url?: string | null
          website_url?: string | null
        }
        Update: {
          api_key?: string
          api_secret?: string
          avg_response_ms?: number
          can_read?: boolean
          can_write?: boolean
          contact_email?: string | null
          created_at?: string
          error_count?: number
          id?: string
          is_enabled?: boolean
          last_error?: string | null
          last_error_at?: string | null
          last_request_at?: string | null
          name?: string
          notes?: string | null
          rate_limit_per_min?: number
          request_count?: number
          scopes?: Json
          subscription_expires_at?: string | null
          subscription_plan?: string
          updated_at?: string
          wallet_balance?: number
          webhook_url?: string | null
          website_url?: string | null
        }
        Relationships: []
      }
      payment_api_keys: {
        Row: {
          created_at: string
          created_by: string | null
          id: string
          key_hash: string
          key_prefix: string
          label: string
          last_used_at: string | null
          revoked_at: string | null
          status: string
        }
        Insert: {
          created_at?: string
          created_by?: string | null
          id?: string
          key_hash: string
          key_prefix: string
          label: string
          last_used_at?: string | null
          revoked_at?: string | null
          status?: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          id?: string
          key_hash?: string
          key_prefix?: string
          label?: string
          last_used_at?: string | null
          revoked_at?: string | null
          status?: string
        }
        Relationships: []
      }
      payment_gateways: {
        Row: {
          account_value: string | null
          created_at: string
          fee: string
          id: string
          instructions: string | null
          logo_url: string | null
          name: string
          network: string | null
          sort_order: number
          status: string
          type: string
          updated_at: string
        }
        Insert: {
          account_value?: string | null
          created_at?: string
          fee?: string
          id?: string
          instructions?: string | null
          logo_url?: string | null
          name: string
          network?: string | null
          sort_order?: number
          status?: string
          type?: string
          updated_at?: string
        }
        Update: {
          account_value?: string | null
          created_at?: string
          fee?: string
          id?: string
          instructions?: string | null
          logo_url?: string | null
          name?: string
          network?: string | null
          sort_order?: number
          status?: string
          type?: string
          updated_at?: string
        }
        Relationships: []
      }
      payment_sms_inbox: {
        Row: {
          amount: number | null
          api_key_id: string | null
          consumed_at: string | null
          created_at: string
          id: string
          matched_log_id: string | null
          payment_method: string
          raw_sms_text: string | null
          received_at: string
          sender_number: string | null
          trx_id: string
          trx_key: string | null
        }
        Insert: {
          amount?: number | null
          api_key_id?: string | null
          consumed_at?: string | null
          created_at?: string
          id?: string
          matched_log_id?: string | null
          payment_method?: string
          raw_sms_text?: string | null
          received_at?: string
          sender_number?: string | null
          trx_id: string
          trx_key?: string | null
        }
        Update: {
          amount?: number | null
          api_key_id?: string | null
          consumed_at?: string | null
          created_at?: string
          id?: string
          matched_log_id?: string | null
          payment_method?: string
          raw_sms_text?: string | null
          received_at?: string
          sender_number?: string | null
          trx_id?: string
          trx_key?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "payment_sms_inbox_api_key_id_fkey"
            columns: ["api_key_id"]
            isOneToOne: false
            referencedRelation: "payment_api_keys"
            referencedColumns: ["id"]
          },
        ]
      }
      payment_verification_logs: {
        Row: {
          amount: number | null
          attempt_no: number
          created_at: string
          customer_submitted_trx_id: string | null
          id: string
          note: string | null
          order_id: string | null
          payment_method: string | null
          raw_sms_text: string | null
          reviewed_by: string | null
          sender_number: string | null
          sms_amount: number | null
          sms_trx_id: string | null
          status: string
          trx_key: string | null
          user_id: string | null
          verified_at: string | null
        }
        Insert: {
          amount?: number | null
          attempt_no?: number
          created_at?: string
          customer_submitted_trx_id?: string | null
          id?: string
          note?: string | null
          order_id?: string | null
          payment_method?: string | null
          raw_sms_text?: string | null
          reviewed_by?: string | null
          sender_number?: string | null
          sms_amount?: number | null
          sms_trx_id?: string | null
          status?: string
          trx_key?: string | null
          user_id?: string | null
          verified_at?: string | null
        }
        Update: {
          amount?: number | null
          attempt_no?: number
          created_at?: string
          customer_submitted_trx_id?: string | null
          id?: string
          note?: string | null
          order_id?: string | null
          payment_method?: string | null
          raw_sms_text?: string | null
          reviewed_by?: string | null
          sender_number?: string | null
          sms_amount?: number | null
          sms_trx_id?: string | null
          status?: string
          trx_key?: string | null
          user_id?: string | null
          verified_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "payment_verification_logs_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
      products: {
        Row: {
          category_id: string | null
          category_key: string | null
          created_at: string
          delivery_time: string | null
          description: string | null
          external_url: string | null
          gradient: string | null
          icon: string | null
          id: string
          image: string | null
          input_fields: Json
          input_label: string | null
          input_placeholder: string | null
          low_stock_threshold: number
          name: string
          packages: Json
          price: number
          rules: Json
          slug: string | null
          status: string
          stock: number
          updated_at: string
          video_url: string | null
          deleted_at: string | null
          deleted_by: string | null
          discount_percent: number
        }
        Insert: {
          category_id?: string | null
          category_key?: string | null
          created_at?: string
          delivery_time?: string | null
          description?: string | null
          external_url?: string | null
          gradient?: string | null
          icon?: string | null
          id?: string
          image?: string | null
          input_fields?: Json
          input_label?: string | null
          input_placeholder?: string | null
          low_stock_threshold?: number
          name: string
          packages?: Json
          price?: number
          rules?: Json
          slug?: string | null
          status?: string
          stock?: number
          updated_at?: string
          video_url?: string | null
          deleted_at?: string | null
          deleted_by?: string | null
          discount_percent?: number
        }
        Update: {
          category_id?: string | null
          category_key?: string | null
          created_at?: string
          delivery_time?: string | null
          description?: string | null
          external_url?: string | null
          gradient?: string | null
          icon?: string | null
          id?: string
          image?: string | null
          input_fields?: Json
          input_label?: string | null
          input_placeholder?: string | null
          low_stock_threshold?: number
          name?: string
          packages?: Json
          price?: number
          rules?: Json
          slug?: string | null
          status?: string
          stock?: number
          updated_at?: string
          video_url?: string | null
          deleted_at?: string | null
          deleted_by?: string | null
          discount_percent?: number
        }
        Relationships: [
          {
            foreignKeyName: "products_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
        ]
      }
      profiles: {
        Row: {
          address: string | null
          avatar_url: string | null
          avatar_url_new: string | null
          balance: number
          banned: boolean
          bio: string | null
          country: string | null
          created_at: string
          date_of_birth: string | null
          email: string | null
          full_name: string | null
          gender: string | null
          id: string
          name: string | null
          phone: string | null
          referral_code: string | null
          referred_by: string | null
          updated_at: string
        }
        Insert: {
          address?: string | null
          avatar_url?: string | null
          avatar_url_new?: string | null
          balance?: number
          banned?: boolean
          bio?: string | null
          country?: string | null
          created_at?: string
          date_of_birth?: string | null
          email?: string | null
          full_name?: string | null
          gender?: string | null
          id: string
          name?: string | null
          phone?: string | null
          referral_code?: string | null
          referred_by?: string | null
          updated_at?: string
        }
        Update: {
          address?: string | null
          avatar_url?: string | null
          avatar_url_new?: string | null
          balance?: number
          banned?: boolean
          bio?: string | null
          country?: string | null
          created_at?: string
          date_of_birth?: string | null
          email?: string | null
          full_name?: string | null
          gender?: string | null
          id?: string
          name?: string | null
          phone?: string | null
          referral_code?: string | null
          referred_by?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "profiles_referred_by_fkey"
            columns: ["referred_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      rate_limit_hits: {
        Row: {
          created_at: string
          id: number
          key_id: string | null
          user_id: string | null
        }
        Insert: {
          created_at?: string
          id?: number
          key_id?: string | null
          user_id?: string | null
        }
        Update: {
          created_at?: string
          id?: number
          key_id?: string | null
          user_id?: string | null
        }
        Relationships: []
      }
      redeem_code_redemptions: {
        Row: {
          amount: number | null
          code_id: string
          created_at: string
          id: string
          kind: string
          order_id: string | null
          percent: number | null
          user_id: string
        }
        Insert: {
          amount?: number | null
          code_id: string
          created_at?: string
          id?: string
          kind: string
          order_id?: string | null
          percent?: number | null
          user_id: string
        }
        Update: {
          amount?: number | null
          code_id?: string
          created_at?: string
          id?: string
          kind?: string
          order_id?: string | null
          percent?: number | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "redeem_code_redemptions_code_id_fkey"
            columns: ["code_id"]
            isOneToOne: false
            referencedRelation: "redeem_codes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "redeem_code_redemptions_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
      redeem_codes: {
        Row: {
          code: string
          created_at: string
          expires: string | null
          id: string
          status: string
          updated_at: string
          usage_limit: number | null
          used_count: number
          value: string
        }
        Insert: {
          code: string
          created_at?: string
          expires?: string | null
          id?: string
          status?: string
          updated_at?: string
          usage_limit?: number | null
          used_count?: number
          value?: string
        }
        Update: {
          code?: string
          created_at?: string
          expires?: string | null
          id?: string
          status?: string
          updated_at?: string
          usage_limit?: number | null
          used_count?: number
          value?: string
        }
        Relationships: []
      }
      referrals: {
        Row: {
          bonus_amount: number
          created_at: string
          id: string
          referred_id: string
          referrer_id: string
          rewarded_at: string | null
          status: string
        }
        Insert: {
          bonus_amount?: number
          created_at?: string
          id?: string
          referred_id: string
          referrer_id: string
          rewarded_at?: string | null
          status?: string
        }
        Update: {
          bonus_amount?: number
          created_at?: string
          id?: string
          referred_id?: string
          referrer_id?: string
          rewarded_at?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "referrals_referred_id_fkey"
            columns: ["referred_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referrals_referrer_id_fkey"
            columns: ["referrer_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      shard_routing: {
        Row: {
          created_at: string
          entity: string
          entity_id: string
          id: string
          shard_id: string
        }
        Insert: {
          created_at?: string
          entity: string
          entity_id: string
          id?: string
          shard_id: string
        }
        Update: {
          created_at?: string
          entity?: string
          entity_id?: string
          id?: string
          shard_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "shard_routing_shard_id_fkey"
            columns: ["shard_id"]
            isOneToOne: false
            referencedRelation: "db_shards"
            referencedColumns: ["id"]
          },
        ]
      }
      sliders: {
        Row: {
          created_at: string
          id: string
          image_url: string | null
          link: string | null
          sort_order: number
          status: string
          title: string
          updated_at: string
        }
        Insert: {
          created_at?: string
          id?: string
          image_url?: string | null
          link?: string | null
          sort_order?: number
          status?: string
          title: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: string
          image_url?: string | null
          link?: string | null
          sort_order?: number
          status?: string
          title?: string
          updated_at?: string
        }
        Relationships: []
      }
      social_links: {
        Row: {
          created_at: string
          group_name: string
          icon: string | null
          id: string
          platform: string
          sort_order: number
          status: string
          updated_at: string
          url: string
        }
        Insert: {
          created_at?: string
          group_name?: string
          icon?: string | null
          id?: string
          platform: string
          sort_order?: number
          status?: string
          updated_at?: string
          url: string
        }
        Update: {
          created_at?: string
          group_name?: string
          icon?: string | null
          id?: string
          platform?: string
          sort_order?: number
          status?: string
          updated_at?: string
          url?: string
        }
        Relationships: []
      }
      super_admins: {
        Row: {
          created_at: string
          id: string
          identifier: string
          kind: string
          note: string | null
        }
        Insert: {
          created_at?: string
          id?: string
          identifier: string
          kind: string
          note?: string | null
        }
        Update: {
          created_at?: string
          id?: string
          identifier?: string
          kind?: string
          note?: string | null
        }
        Relationships: []
      }
      support_links: {
        Row: {
          created_at: string
          id: string
          label: string
          sort_order: number
          status: string
          type: string
          updated_at: string
          url: string
        }
        Insert: {
          created_at?: string
          id?: string
          label: string
          sort_order?: number
          status?: string
          type?: string
          updated_at?: string
          url: string
        }
        Update: {
          created_at?: string
          id?: string
          label?: string
          sort_order?: number
          status?: string
          type?: string
          updated_at?: string
          url?: string
        }
        Relationships: []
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
      wallet_topups: {
        Row: {
          amount: number
          approved_at: string | null
          approved_by: string | null
          created_at: string
          id: string
          matched_sms: string | null
          method: string
          note: string | null
          order_id: string | null
          sender: string | null
          status: string
          trx_id: string
          trx_key: string | null
          updated_at: string
          user_id: string
        }
        Insert: {
          amount: number
          approved_at?: string | null
          approved_by?: string | null
          created_at?: string
          id?: string
          matched_sms?: string | null
          method: string
          note?: string | null
          order_id?: string | null
          sender?: string | null
          status?: string
          trx_id: string
          trx_key?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          amount?: number
          approved_at?: string | null
          approved_by?: string | null
          created_at?: string
          id?: string
          matched_sms?: string | null
          method?: string
          note?: string | null
          order_id?: string | null
          sender?: string | null
          status?: string
          trx_id?: string
          trx_key?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      support_tickets: DbTable<
        { id: string; user_id: string | null; subject: string; description: string; status: string; priority: string; assigned_to: string | null; created_at: string; updated_at: string; last_reply_at: string | null },
        { id?: string; user_id?: string | null; subject: string; description?: string; status?: string; priority?: string; assigned_to?: string | null; created_at?: string; updated_at?: string; last_reply_at?: string | null }
      >
      support_ticket_messages: DbTable<
        { id: string; ticket_id: string; sender_id: string | null; sender_role: string; message: string; created_at: string },
        { id?: string; ticket_id: string; sender_id?: string | null; sender_role: string; message: string; created_at?: string }
      >
      inventory_movements: DbTable<
        { id: string; product_id: string; change: number; reason: string; actor_id: string | null; created_at: string },
        { id?: string; product_id: string; change: number; reason: string; actor_id?: string | null; created_at?: string }
      >
      coupons: DbTable<
        { id: string; code: string; description: string; discount_type: string; discount_value: number; starts_at: string | null; expires_at: string | null; usage_limit: number | null; usage_count: number; min_order_amount: number; is_active: boolean; created_by: string | null; created_at: string; updated_at: string },
        { id?: string; code: string; description?: string; discount_type: string; discount_value: number; starts_at?: string | null; expires_at?: string | null; usage_limit?: number | null; usage_count?: number; min_order_amount?: number; is_active?: boolean; created_by?: string | null; created_at?: string; updated_at?: string }
      >
      coupon_redemptions: DbTable<
        { id: string; coupon_id: string; user_id: string | null; order_id: string | null; discount_amount: number; created_at: string },
        { id?: string; coupon_id: string; user_id?: string | null; order_id?: string | null; discount_amount: number; created_at?: string }
      >
      wallet_transactions: DbTable<
        { id: string; user_id: string; transaction_type: string; amount: number; reason: string; reference_id: string | null; actor_id: string | null; created_at: string },
        { id?: string; user_id: string; transaction_type: string; amount: number; reason: string; reference_id?: string | null; actor_id?: string | null; created_at?: string }
      >
      wallet_refunds: DbTable<
        { id: string; user_id: string; order_id: string | null; amount: number; reason: string; status: string; requested_by: string | null; reviewed_by: string | null; review_note: string | null; created_at: string; reviewed_at: string | null },
        { id?: string; user_id: string; order_id?: string | null; amount: number; reason: string; status?: string; requested_by?: string | null; reviewed_by?: string | null; review_note?: string | null; created_at?: string; reviewed_at?: string | null }
      >
      staff_permissions: DbTable<
        { user_id: string; page_key: string; can_view: boolean; can_create: boolean; can_edit: boolean; can_delete: boolean; updated_by: string | null; updated_at: string },
        { user_id: string; page_key: string; can_view?: boolean; can_create?: boolean; can_edit?: boolean; can_delete?: boolean; updated_by?: string | null; updated_at?: string }
      >
      content_pages: DbTable<
        { id: string; slug: string; title: string; summary: string; body: string; content_type: string; status: string; published_at: string | null; created_by: string | null; created_at: string; updated_at: string },
        { id?: string; slug: string; title: string; summary?: string; body?: string; content_type?: string; status?: string; published_at?: string | null; created_by?: string | null; created_at?: string; updated_at?: string }
      >
      mcp_server_settings: DbTable<
        { id: string; enabled: boolean; allowed_tools: string[]; data_scopes: string[]; custom_instructions: string; include_customer_email: boolean; updated_by: string | null; updated_at: string },
        { id?: string; enabled?: boolean; allowed_tools?: string[]; data_scopes?: string[]; custom_instructions?: string; include_customer_email?: boolean; updated_by?: string | null; updated_at?: string }
      >
      mcp_client_access: DbTable<
        { client_id: string; client_name: string; allowed_tools: string[]; allowed_scopes: string[]; enabled: boolean; created_by: string | null; created_at: string; updated_at: string },
        { client_id: string; client_name: string; allowed_tools?: string[]; allowed_scopes?: string[]; enabled?: boolean; created_by?: string | null; created_at?: string; updated_at?: string }
      >
      content_revisions: DbTable<
        { id: string; entity: string; entity_id: string; action: string; snapshot: Json; changed_fields: string[]; actor_id: string | null; actor_label: string | null; created_at: string },
        { id?: string; entity: string; entity_id: string; action: string; snapshot?: Json; changed_fields?: string[]; actor_id?: string | null; actor_label?: string | null; created_at?: string }
      >
      site_domains: DbTable<
        { id: string; host: string; is_primary: boolean; is_active: boolean; note: string | null; last_checked_at: string | null; last_status: string | null; created_at: string },
        { id?: string; host: string; is_primary?: boolean; is_active?: boolean; note?: string | null; last_checked_at?: string | null; last_status?: string | null; created_at?: string }
      >
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      __setup_exec: { Args: { sql: string }; Returns: undefined }
      admin_exec_sql: { Args: { sql: string }; Returns: Json }
      admin_adjust_wallet_balance: { Args: { _actor: string; _amount: number; _reason: string; _user_id: string }; Returns: number }
      adjust_admin_inventory_stock: { Args: { _change: number; _product_id: string; _reason: string }; Returns: number }
      ai_get_chat_messages: {
        Args: { p_chat_id: string; p_user_id: string }
        Returns: Json
      }
      ai_permission_allowed: {
        Args: { _key: string; _uid: string }
        Returns: boolean
      }
      ai_save_chat_messages: {
        Args: {
          p_chat_id: string
          p_messages: Json
          p_model: string
          p_provider: string
          p_title: string
          p_user_id: string
        }
        Returns: Json
      }
      approve_wallet_topup: {
        Args: { _actor: string; _sms?: string; _topup_id: string }
        Returns: Json
      }
      check_device_ban: { Args: { _device_id: string }; Returns: Json }
      generate_referral_code: { Args: never; Returns: string }
      get_my_referrals: {
        Args: { _user_id: string }
        Returns: {
          bonus_amount: number
          created_at: string
          id: string
          referred_name: string
          referred_spent: number
          rewarded_at: string
          spend_threshold: number
          status: string
        }[]
      }
      is_super_admin: { Args: { _uid: string }; Returns: boolean }
      normalize_package_prices: { Args: { packages: Json }; Returns: Json }
      partner_wallet_debit: {
        Args: { _amount: number; _partner_id: string; _reference: string }
        Returns: number
      }
      record_admin_attempt: {
        Args: { _device_id: string; _email: string; _ok: boolean }
        Returns: Json
      }
      try_credit_wallet_topup: {
        Args: { _trx_key: string }
        Returns: Json
      }
      create_user_order: {
        Args: {
          p_account_link: string
          p_package_label: string
          p_payment_method: string
          p_product_slug: string
          p_trx_id?: string
          p_coupon_code?: string
          p_redeem_code?: string
        }
        Returns: Json
      }
      validate_redeem_discount: {
        Args: { p_amount: number; p_code: string }
        Returns: Json
      }
      redeem_discount_percent: {
        Args: { p_value: string }
        Returns: number
      }
      apply_redeem_credit: {
        Args: {
          _amount: number
          _code_id: string
          _reason: string
          _user_id: string
        }
        Returns: number
      }
      create_wallet_topup: {
        Args: { p_amount: number; p_method: string; p_sender: string; p_trx_id: string }
        Returns: Json
      }
      validate_coupon: {
        Args: { p_amount: number; p_code: string }
        Returns: Json
      }
      decrement_product_stock: {
        Args: { p_actor?: string; p_product_slug: string; p_reason?: string }
        Returns: number
      }
    }
    Enums: {
      app_role: "admin" | "moderator" | "viewer"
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
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never,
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
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never,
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
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never,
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
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never,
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
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never,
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
      app_role: ["admin", "moderator", "viewer"],
    },
  },
} as const
