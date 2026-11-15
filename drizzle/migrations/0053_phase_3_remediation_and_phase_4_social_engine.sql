-- Migration 0053: Phase 3 Final Remediation & Phase 4 Social Interactions, Coin Gifting, Activity & Moderation Engine
-- Authoritative sequential migration following 0052_phase_3_referral_and_onboarding_engine.sql
-- Workstream A: Security grant hardening + referral dashboard UX clarity (WITHOUT modifying live commercial referral_reward_rules amounts)
-- Workstream B: Product & service comments, 1-level replies, reports, atomic coin gifting, unified notifications & preferences, Realtime & admin moderation

-- ============================================================================
-- 1. WORKSTREAM A: EXECUTE GRANT HARDENING FOR TRIGGER & PRIVILEGED FUNCTIONS
-- ============================================================================

DO $$
DECLARE
  v_sig text;
  v_internal_triggers text[] := ARRAY[
    'public.trg_referral_listing_milestone()',
    'public.trg_referral_profile_milestone()',
    'public.trg_referral_subscription_milestone()',
    'public.handle_new_user()',
    'public.handle_profile_wallet_creation()',
    'public.hook_payment_submission_coin_settlement()',
    'public.audit_coin_config_change()',
    'public.prevent_coin_ledger_mutation()',
    'public.prevent_coin_transaction_mutation()',
    'public.notification_guard()'
  ];
BEGIN
  FOREACH v_sig IN ARRAY v_internal_triggers LOOP
    IF to_regprocedure(v_sig) IS NOT NULL THEN
      EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated;', v_sig);
    END IF;
  END LOOP;
END $$;

DO $$
BEGIN
  IF to_regprocedure('public.spend_coins_for_activity(uuid, text, uuid, jsonb)') IS NOT NULL THEN
    REVOKE ALL ON FUNCTION public.spend_coins_for_activity(uuid, text, uuid, jsonb) FROM PUBLIC, anon;
    GRANT EXECUTE ON FUNCTION public.spend_coins_for_activity(uuid, text, uuid, jsonb) TO authenticated, service_role;
  END IF;

  IF to_regprocedure('public.set_payment_auto_approval_config(boolean, integer, integer, integer, integer)') IS NOT NULL THEN
    REVOKE ALL ON FUNCTION public.set_payment_auto_approval_config(boolean, integer, integer, integer, integer) FROM PUBLIC, anon;
    GRANT EXECUTE ON FUNCTION public.set_payment_auto_approval_config(boolean, integer, integer, integer, integer) TO authenticated, service_role;
  END IF;
END $$;

-- ============================================================================
-- 2. WORKSTREAM B: NOTIFICATION PREFERENCES, DELIVERY LOGS & NOTIFICATIONS UPGRADE
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.notification_preferences (
  user_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  comments_enabled boolean NOT NULL DEFAULT true,
  replies_enabled boolean NOT NULL DEFAULT true,
  gifts_enabled boolean NOT NULL DEFAULT true,
  referral_updates_enabled boolean NOT NULL DEFAULT true,
  system_alerts_enabled boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.notification_preferences ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "notification_preferences_owner_select" ON public.notification_preferences;
CREATE POLICY "notification_preferences_owner_select"
  ON public.notification_preferences
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid() OR public.is_admin());

DROP POLICY IF EXISTS "notification_preferences_owner_update" ON public.notification_preferences;
CREATE POLICY "notification_preferences_owner_update"
  ON public.notification_preferences
  FOR UPDATE
  TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

REVOKE ALL ON public.notification_preferences FROM PUBLIC, anon;
GRANT SELECT, UPDATE ON public.notification_preferences TO authenticated;
GRANT ALL ON public.notification_preferences TO service_role;

CREATE TABLE IF NOT EXISTS public.notification_delivery_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE,
  notification_type text NOT NULL,
  category text NOT NULL,
  status text NOT NULL CHECK (status IN ('delivered', 'skipped_by_preference', 'duplicate_suppressed', 'failed')),
  reason text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_notification_delivery_logs_created
  ON public.notification_delivery_logs(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notification_delivery_logs_status
  ON public.notification_delivery_logs(status, created_at DESC);

ALTER TABLE public.notification_delivery_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "notification_delivery_logs_admin_select" ON public.notification_delivery_logs;
CREATE POLICY "notification_delivery_logs_admin_select"
  ON public.notification_delivery_logs
  FOR SELECT
  TO authenticated
  USING (public.is_admin());

REVOKE ALL ON public.notification_delivery_logs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.notification_delivery_logs TO authenticated;
GRANT ALL ON public.notification_delivery_logs TO service_role;

-- Upgrade public.notifications while preserving every existing row & trigger guarantee
ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS category text NOT NULL DEFAULT 'zitro',
  ADD COLUMN IF NOT EXISTS actor_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS source_type text,
  ADD COLUMN IF NOT EXISTS source_id uuid,
  ADD COLUMN IF NOT EXISTS listing_type text,
  ADD COLUMN IF NOT EXISTS listing_id uuid,
  ADD COLUMN IF NOT EXISTS comment_id uuid,
  ADD COLUMN IF NOT EXISTS action_url text,
  ADD COLUMN IF NOT EXISTS is_mandatory boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS idempotency_key text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.notifications'::regclass
      AND conname = 'notifications_category_check'
  ) THEN
    ALTER TABLE public.notifications
      ADD CONSTRAINT notifications_category_check CHECK (category IN ('comments', 'gifts', 'zitro'));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.notifications'::regclass
      AND conname = 'notifications_listing_type_check'
  ) THEN
    ALTER TABLE public.notifications
      ADD CONSTRAINT notifications_listing_type_check CHECK (listing_type IS NULL OR listing_type IN ('product', 'service'));
  END IF;
END $$;

-- Backfill helpful action_url & category for existing notifications cleanly (bypass read_only guard strictly during migration backfill)
ALTER TABLE public.notifications DISABLE TRIGGER notifications_read_only;

UPDATE public.notifications
SET
  category = CASE
    WHEN type IN ('listing_comment', 'comment_reply') THEN 'comments'
    WHEN type IN ('coin_gift_received') THEN 'gifts'
    ELSE 'zitro'
  END,
  source_type = coalesce(source_type, entity_type, type),
  source_id = coalesce(source_id, entity_id),
  action_url = coalesce(
    action_url,
    CASE
      WHEN type LIKE 'referral%' OR entity_type IN ('referral_reward', 'referral_milestone') THEN '/referrals'
      WHEN type LIKE '%wallet%' OR type LIKE '%coin%' THEN '/wallet'
      WHEN type = 'subscription' OR entity_type = 'subscription' THEN '/subscription'
      WHEN type = 'moderation' THEN '/profile'
      ELSE '/activity'
    END
  )
WHERE source_type IS NULL OR action_url IS NULL;

ALTER TABLE public.notifications ENABLE TRIGGER notifications_read_only;

CREATE UNIQUE INDEX IF NOT EXISTS idx_notifications_idempotency
  ON public.notifications (idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_notifications_user_created
  ON public.notifications (user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_notifications_user_cat_created
  ON public.notifications (user_id, category, created_at DESC);

-- Automatic enrichment trigger so any legacy trigger inserting into public.notifications gets accurate category & action_url
CREATE OR REPLACE FUNCTION public.trg_notifications_enrich_defaults()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.category IS NULL OR NEW.category NOT IN ('comments', 'gifts', 'zitro') THEN
    NEW.category := CASE
      WHEN NEW.type IN ('listing_comment', 'comment_reply') THEN 'comments'
      WHEN NEW.type IN ('coin_gift_received') THEN 'gifts'
      ELSE 'zitro'
    END;
  ELSIF NEW.category = 'zitro' AND NEW.type IN ('listing_comment', 'comment_reply') THEN
    NEW.category := 'comments';
  ELSIF NEW.category = 'zitro' AND NEW.type = 'coin_gift_received' THEN
    NEW.category := 'gifts';
  END IF;

  NEW.source_type := coalesce(NEW.source_type, NEW.entity_type, NEW.type);
  NEW.source_id := coalesce(NEW.source_id, NEW.entity_id);

  IF NEW.action_url IS NULL OR btrim(NEW.action_url) = '' THEN
    NEW.action_url := CASE
      WHEN NEW.type = 'referral_reward_credited' THEN '/referrals'
      WHEN NEW.type LIKE 'referral%' OR NEW.entity_type IN ('referral_reward', 'referral_milestone') THEN '/referrals'
      WHEN NEW.type IN ('coin_gift_received', 'wallet_credit', 'wallet_reversal') THEN '/wallet'
      WHEN NEW.type = 'subscription' OR NEW.entity_type = 'subscription' THEN '/subscription'
      WHEN NEW.type = 'moderation' THEN '/profile'
      ELSE '/activity'
    END;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.trg_notifications_enrich_defaults() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS notifications_enrich_defaults ON public.notifications;
CREATE TRIGGER notifications_enrich_defaults
  BEFORE INSERT ON public.notifications
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_notifications_enrich_defaults();

-- Enable Supabase Realtime on public.notifications
ALTER TABLE public.notifications REPLICA IDENTITY FULL;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'notifications'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
    END IF;
  END IF;
END $$;

-- Hardened internal dispatcher respecting preferences & idempotency
CREATE OR REPLACE FUNCTION public.emit_user_notification(
  p_user_id uuid,
  p_type text,
  p_category text,
  p_title text,
  p_body text,
  p_actor_id uuid DEFAULT NULL,
  p_source_type text DEFAULT NULL,
  p_source_id uuid DEFAULT NULL,
  p_listing_type text DEFAULT NULL,
  p_listing_id uuid DEFAULT NULL,
  p_comment_id uuid DEFAULT NULL,
  p_action_url text DEFAULT '/activity',
  p_is_mandatory boolean DEFAULT false,
  p_metadata jsonb DEFAULT '{}'::jsonb,
  p_idempotency_key text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_prefs public.notification_preferences;
  v_allow boolean := true;
  v_notif_id uuid;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN NULL;
  END IF;

  IF p_idempotency_key IS NOT NULL THEN
    SELECT id INTO v_notif_id
    FROM public.notifications
    WHERE idempotency_key = p_idempotency_key
    LIMIT 1;
    IF v_notif_id IS NOT NULL THEN
      RETURN v_notif_id;
    END IF;
  END IF;

  INSERT INTO public.notification_preferences (user_id)
  VALUES (p_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  SELECT * INTO v_prefs
  FROM public.notification_preferences
  WHERE user_id = p_user_id;

  IF NOT coalesce(p_is_mandatory, false) THEN
    IF p_type = 'listing_comment' AND NOT coalesce(v_prefs.comments_enabled, true) THEN
      v_allow := false;
    ELSIF p_type = 'comment_reply' AND NOT coalesce(v_prefs.replies_enabled, true) THEN
      v_allow := false;
    ELSIF p_category = 'gifts' AND NOT coalesce(v_prefs.gifts_enabled, true) THEN
      v_allow := false;
    ELSIF p_type LIKE 'referral%' AND NOT coalesce(v_prefs.referral_updates_enabled, true) THEN
      v_allow := false;
    ELSIF p_category = 'zitro' AND NOT coalesce(v_prefs.system_alerts_enabled, true) THEN
      v_allow := false;
    END IF;
  END IF;

  IF NOT v_allow THEN
    INSERT INTO public.notification_delivery_logs (user_id, notification_type, category, status, reason, metadata)
    VALUES (p_user_id, p_type, coalesce(p_category, 'zitro'), 'skipped_by_preference', 'User preference disabled', coalesce(p_metadata, '{}'::jsonb));
    RETURN NULL;
  END IF;

  INSERT INTO public.notifications (
    user_id,
    type,
    category,
    title,
    body,
    actor_id,
    source_type,
    source_id,
    entity_type,
    entity_id,
    listing_type,
    listing_id,
    comment_id,
    action_url,
    is_mandatory,
    metadata,
    idempotency_key
  ) VALUES (
    p_user_id,
    p_type,
    coalesce(p_category, 'zitro'),
    p_title,
    coalesce(p_body, ''),
    p_actor_id,
    coalesce(p_source_type, p_type),
    p_source_id,
    coalesce(p_source_type, p_listing_type, p_type),
    coalesce(p_source_id, p_listing_id),
    p_listing_type,
    p_listing_id,
    p_comment_id,
    coalesce(nullif(btrim(p_action_url), ''), '/activity'),
    coalesce(p_is_mandatory, false),
    coalesce(p_metadata, '{}'::jsonb),
    p_idempotency_key
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING
  RETURNING id INTO v_notif_id;

  RETURN v_notif_id;
EXCEPTION WHEN OTHERS THEN
  BEGIN
    INSERT INTO public.notification_delivery_logs (user_id, notification_type, category, status, reason, metadata)
    VALUES (p_user_id, p_type, coalesce(p_category, 'zitro'), 'failed', SQLERRM, coalesce(p_metadata, '{}'::jsonb));
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.emit_user_notification(uuid, text, text, text, text, uuid, text, uuid, text, uuid, uuid, text, boolean, jsonb, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.emit_user_notification(uuid, text, text, text, text, uuid, text, uuid, text, uuid, uuid, text, boolean, jsonb, text) TO service_role;

-- ============================================================================
-- 3. WORKSTREAM B: LISTING COMMENTS, 1-LEVEL REPLIES & COMMENT REPORTS
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.listing_comments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entity_type text NOT NULL CHECK (entity_type IN ('product', 'service')),
  entity_id uuid NOT NULL,
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  author_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  parent_comment_id uuid REFERENCES public.listing_comments(id) ON DELETE CASCADE,
  root_comment_id uuid REFERENCES public.listing_comments(id) ON DELETE CASCADE,
  body text NOT NULL CHECK (char_length(btrim(body)) BETWEEN 1 AND 1500),
  status text NOT NULL DEFAULT 'published' CHECK (status IN ('published', 'hidden', 'removed_by_author', 'removed_by_admin', 'pending_review')),
  moderation_reason text,
  moderated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  moderated_at timestamptz,
  edited_at timestamptz,
  is_pinned boolean NOT NULL DEFAULT false,
  gift_coins_total bigint NOT NULL DEFAULT 0 CHECK (gift_coins_total >= 0),
  gift_count integer NOT NULL DEFAULT 0 CHECK (gift_count >= 0),
  replies_count integer NOT NULL DEFAULT 0 CHECK (replies_count >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_listing_comments_top
  ON public.listing_comments (entity_type, entity_id, created_at DESC)
  WHERE parent_comment_id IS NULL;

CREATE INDEX IF NOT EXISTS idx_listing_comments_replies
  ON public.listing_comments (parent_comment_id, created_at ASC)
  WHERE parent_comment_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_listing_comments_author
  ON public.listing_comments (author_user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_listing_comments_status
  ON public.listing_comments (status, created_at DESC);

ALTER TABLE public.listing_comments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "listing_comments_public_read" ON public.listing_comments;
CREATE POLICY "listing_comments_public_read"
  ON public.listing_comments
  FOR SELECT
  TO anon, authenticated
  USING (
    public.is_admin()
    OR author_user_id = auth.uid()
    OR (
      status = 'published'
      AND (
        (entity_type = 'product' AND EXISTS (
          SELECT 1 FROM public.listings l
          JOIN public.sellers s ON s.id = l.seller_id
          WHERE l.id = listing_comments.entity_id AND l.status = 'published' AND s.status = 'active'
        ))
        OR
        (entity_type = 'service' AND EXISTS (
          SELECT 1 FROM public.services sv
          JOIN public.sellers s ON s.id = sv.seller_id
          WHERE sv.id = listing_comments.entity_id AND sv.status = 'published' AND s.status = 'active'
        ))
      )
    )
  );

-- Enforce mutations strictly via hardened RPCs
REVOKE ALL ON public.listing_comments FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.listing_comments TO anon, authenticated;
GRANT ALL ON public.listing_comments TO service_role;

-- Validation trigger preserving strict product/service isolation & 1-level threading
CREATE OR REPLACE FUNCTION public.trg_validate_listing_comment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_seller_id uuid;
  v_seller_status text;
  v_parent public.listing_comments;
BEGIN
  IF NEW.entity_type = 'product' THEN
    SELECT l.seller_id, s.status::text
    INTO v_seller_id, v_seller_status
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    WHERE l.id = NEW.entity_id AND l.status = 'published';
  ELSIF NEW.entity_type = 'service' THEN
    SELECT sv.seller_id, s.status::text
    INTO v_seller_id, v_seller_status
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    WHERE sv.id = NEW.entity_id AND sv.status = 'published';
  END IF;

  IF v_seller_id IS NULL OR v_seller_status <> 'active' THEN
    RAISE EXCEPTION 'ENTITY_NOT_AVAILABLE: Comments are only allowed on published, active listings';
  END IF;

  NEW.seller_id := v_seller_id;
  NEW.body := regexp_replace(btrim(NEW.body), '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g');
  IF char_length(btrim(NEW.body)) = 0 THEN
    RAISE EXCEPTION 'INVALID_COMMENT_BODY: Comment cannot be empty';
  END IF;

  IF NEW.parent_comment_id IS NOT NULL THEN
    SELECT * INTO v_parent FROM public.listing_comments WHERE id = NEW.parent_comment_id;
    IF v_parent.id IS NULL THEN
      RAISE EXCEPTION 'PARENT_NOT_FOUND: Target comment does not exist';
    END IF;
    IF v_parent.entity_type <> NEW.entity_type OR v_parent.entity_id <> NEW.entity_id THEN
      RAISE EXCEPTION 'CROSS_ENTITY_REPLY_FORBIDDEN: Reply must belong to the same listing';
    END IF;
    IF v_parent.parent_comment_id IS NOT NULL THEN
      RAISE EXCEPTION 'NESTED_REPLY_FORBIDDEN: Only 1 level of replies is allowed under top-level comments';
    END IF;
    IF v_parent.status <> 'published' THEN
      RAISE EXCEPTION 'PARENT_UNAVAILABLE: Cannot reply to an unavailable comment';
    END IF;
    NEW.root_comment_id := v_parent.id;
  ELSE
    NEW.root_comment_id := NULL;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.trg_validate_listing_comment() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS listing_comments_validate ON public.listing_comments;
CREATE TRIGGER listing_comments_validate
  BEFORE INSERT ON public.listing_comments
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_validate_listing_comment();

-- Keep parent replies_count synchronized accurately
CREATE OR REPLACE FUNCTION public.trg_sync_comment_replies_count()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_parent_id uuid := coalesce(NEW.parent_comment_id, OLD.parent_comment_id);
BEGIN
  IF v_parent_id IS NOT NULL THEN
    UPDATE public.listing_comments
    SET replies_count = (
      SELECT count(*)
      FROM public.listing_comments c
      WHERE c.parent_comment_id = v_parent_id
        AND c.status = 'published'
    ),
    updated_at = now()
    WHERE id = v_parent_id;
  END IF;
  RETURN coalesce(NEW, OLD);
END;
$$;

REVOKE ALL ON FUNCTION public.trg_sync_comment_replies_count() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS listing_comments_sync_replies ON public.listing_comments;
CREATE TRIGGER listing_comments_sync_replies
  AFTER INSERT OR UPDATE OF status OR DELETE ON public.listing_comments
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_sync_comment_replies_count();

CREATE TABLE IF NOT EXISTS public.listing_comment_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  comment_id uuid NOT NULL REFERENCES public.listing_comments(id) ON DELETE CASCADE,
  reporter_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  reason_category text NOT NULL CHECK (reason_category IN ('spam', 'harassment', 'scam', 'inappropriate', 'misleading', 'other')),
  details text CHECK (details IS NULL OR char_length(btrim(details)) <= 600),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'reviewing', 'resolved_removed', 'resolved_dismissed')),
  reviewed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  resolution_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT listing_comment_reports_unique_user UNIQUE (comment_id, reporter_user_id)
);

CREATE INDEX IF NOT EXISTS idx_comment_reports_status_created
  ON public.listing_comment_reports (status, created_at DESC);

ALTER TABLE public.listing_comment_reports ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "comment_reports_owner_or_admin_read" ON public.listing_comment_reports;
CREATE POLICY "comment_reports_owner_or_admin_read"
  ON public.listing_comment_reports
  FOR SELECT
  TO authenticated
  USING (reporter_user_id = auth.uid() OR public.is_admin());

REVOKE ALL ON public.listing_comment_reports FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.listing_comment_reports TO authenticated;
GRANT ALL ON public.listing_comment_reports TO service_role;

-- ============================================================================
-- 4. WORKSTREAM B: SOCIAL COIN GIFTING & MODERATION AUDIT LOGS
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.coin_gifts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  gift_context text NOT NULL CHECK (gift_context IN ('listing_comment', 'comment_reply')),
  entity_type text NOT NULL CHECK (entity_type IN ('product', 'service')),
  entity_id uuid NOT NULL,
  comment_id uuid NOT NULL REFERENCES public.listing_comments(id) ON DELETE RESTRICT,
  sender_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  recipient_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  coin_amount bigint NOT NULL CHECK (coin_amount > 0 AND coin_amount <= 50000),
  note text CHECK (note IS NULL OR char_length(btrim(note)) <= 200),
  sender_transaction_id uuid NOT NULL REFERENCES public.coin_transactions(id) ON DELETE RESTRICT,
  recipient_transaction_id uuid NOT NULL REFERENCES public.coin_transactions(id) ON DELETE RESTRICT,
  idempotency_key text NOT NULL UNIQUE,
  status text NOT NULL DEFAULT 'completed' CHECK (status IN ('completed', 'flagged', 'reversed')),
  reversal_transaction_id uuid REFERENCES public.coin_transactions(id) ON DELETE SET NULL,
  reversed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reversal_reason text,
  reversed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_gifts_no_self_gift CHECK (sender_user_id <> recipient_user_id)
);

CREATE INDEX IF NOT EXISTS idx_coin_gifts_comment ON public.coin_gifts (comment_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_coin_gifts_sender ON public.coin_gifts (sender_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_coin_gifts_recipient ON public.coin_gifts (recipient_user_id, created_at DESC);

ALTER TABLE public.coin_gifts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "coin_gifts_participant_or_admin_read" ON public.coin_gifts;
CREATE POLICY "coin_gifts_participant_or_admin_read"
  ON public.coin_gifts
  FOR SELECT
  TO authenticated
  USING (
    sender_user_id = auth.uid()
    OR recipient_user_id = auth.uid()
    OR public.is_admin()
  );

REVOKE ALL ON public.coin_gifts FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.coin_gifts TO authenticated;
GRANT ALL ON public.coin_gifts TO service_role;

CREATE TABLE IF NOT EXISTS public.social_moderation_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  action text NOT NULL,
  target_type text NOT NULL,
  target_id uuid NOT NULL,
  previous_data jsonb,
  new_data jsonb,
  reason text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_social_moderation_audit_created
  ON public.social_moderation_audit_logs (created_at DESC);

ALTER TABLE public.social_moderation_audit_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "social_moderation_audit_admin_read" ON public.social_moderation_audit_logs;
CREATE POLICY "social_moderation_audit_admin_read"
  ON public.social_moderation_audit_logs
  FOR SELECT
  TO authenticated
  USING (public.is_admin());

REVOKE ALL ON public.social_moderation_audit_logs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.social_moderation_audit_logs TO authenticated;
GRANT ALL ON public.social_moderation_audit_logs TO service_role;

-- ============================================================================
-- 5. WORKSTREAM B: COMMENT & REPLY PUBLIC READ + AUTHENTICATED MUTATION RPCS
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_listing_comments(
  p_entity_type text,
  p_entity_id uuid,
  p_limit integer DEFAULT 20,
  p_offset integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_viewer_id uuid := auth.uid();
  v_seller_id uuid;
  v_total_published integer := 0;
  v_top_level_count integer := 0;
  v_comments jsonb := '[]'::jsonb;
  v_safe_limit integer := greatest(1, least(coalesce(p_limit, 20), 50));
  v_safe_offset integer := greatest(0, coalesce(p_offset, 0));
BEGIN
  IF p_entity_type NOT IN ('product', 'service') OR p_entity_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_ENTITY: Supported entity types are product and service';
  END IF;

  IF p_entity_type = 'product' THEN
    SELECT l.seller_id INTO v_seller_id
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    WHERE l.id = p_entity_id AND l.status = 'published' AND s.status = 'active';
  ELSE
    SELECT sv.seller_id INTO v_seller_id
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    WHERE sv.id = p_entity_id AND sv.status = 'published' AND s.status = 'active';
  END IF;

  IF v_seller_id IS NULL THEN
    RETURN jsonb_build_object(
      'entity_type', p_entity_type,
      'entity_id', p_entity_id,
      'total_count', 0,
      'top_level_count', 0,
      'has_more', false,
      'comments', '[]'::jsonb
    );
  END IF;

  SELECT count(*) INTO v_total_published
  FROM public.listing_comments c
  WHERE c.entity_type = p_entity_type
    AND c.entity_id = p_entity_id
    AND c.status = 'published';

  SELECT count(*) INTO v_top_level_count
  FROM public.listing_comments c
  WHERE c.entity_type = p_entity_type
    AND c.entity_id = p_entity_id
    AND c.parent_comment_id IS NULL
    AND (c.status = 'published' OR c.replies_count > 0);

  SELECT coalesce(jsonb_agg(row_data ORDER BY sort_pinned DESC, sort_created DESC), '[]'::jsonb)
  INTO v_comments
  FROM (
    SELECT
      c.is_pinned AS sort_pinned,
      c.created_at AS sort_created,
      jsonb_build_object(
        'id', c.id,
        'entity_type', c.entity_type,
        'entity_id', c.entity_id,
        'parent_comment_id', c.parent_comment_id,
        'author_user_id', c.author_user_id,
        'author_display_name', CASE
          WHEN c.status = 'published' THEN coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(p.display_name), ''), 'Zitro Member')
          ELSE 'Zitro Member'
        END,
        'author_avatar_path', CASE WHEN c.status = 'published' THEN ma.storage_path ELSE NULL END,
        'author_storefront_slug', CASE WHEN c.status = 'published' THEN sf.slug ELSE NULL END,
        'is_listing_seller', (c.author_user_id = owner_s.owner_id),
        'is_verified_seller', coalesce(s.is_verified, false),
        'is_own_comment', (v_viewer_id IS NOT NULL AND c.author_user_id = v_viewer_id),
        'can_gift', (
          v_viewer_id IS NOT NULL
          AND c.status = 'published'
          AND c.author_user_id <> v_viewer_id
        ),
        'body', CASE
          WHEN c.status = 'published' THEN c.body
          WHEN c.status = 'removed_by_admin' THEN '[Removed by moderator]'
          ELSE '[Comment deleted by author]'
        END,
        'is_tombstone', (c.status <> 'published'),
        'status', c.status,
        'is_pinned', c.is_pinned,
        'gift_coins_total', c.gift_coins_total,
        'gift_count', c.gift_count,
        'replies_count', c.replies_count,
        'edited_at', c.edited_at,
        'created_at', c.created_at,
        'replies', coalesce((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', r.id,
              'entity_type', r.entity_type,
              'entity_id', r.entity_id,
              'parent_comment_id', r.parent_comment_id,
              'author_user_id', r.author_user_id,
              'author_display_name', coalesce(nullif(btrim(rsf.display_name), ''), nullif(btrim(rp.display_name), ''), 'Zitro Member'),
              'author_avatar_path', rma.storage_path,
              'author_storefront_slug', rsf.slug,
              'is_listing_seller', (r.author_user_id = owner_s.owner_id),
              'is_verified_seller', coalesce(rs.is_verified, false),
              'is_own_comment', (v_viewer_id IS NOT NULL AND r.author_user_id = v_viewer_id),
              'can_gift', (
                v_viewer_id IS NOT NULL
                AND r.status = 'published'
                AND r.author_user_id <> v_viewer_id
              ),
              'body', r.body,
              'is_tombstone', false,
              'status', r.status,
              'gift_coins_total', r.gift_coins_total,
              'gift_count', r.gift_count,
              'edited_at', r.edited_at,
              'created_at', r.created_at
            )
            ORDER BY r.created_at ASC
          )
          FROM public.listing_comments r
          JOIN public.profiles rp ON rp.id = r.author_user_id
          LEFT JOIN public.sellers rs ON rs.owner_id = r.author_user_id AND rs.status = 'active'
          LEFT JOIN public.storefronts rsf ON rsf.seller_id = rs.id
          LEFT JOIN public.media_assets rma ON rma.id = rsf.avatar_media_id
          WHERE r.parent_comment_id = c.id
            AND r.status = 'published'
        ), '[]'::jsonb)
      ) AS row_data
    FROM public.listing_comments c
    JOIN public.sellers owner_s ON owner_s.id = c.seller_id
    JOIN public.profiles p ON p.id = c.author_user_id
    LEFT JOIN public.sellers s ON s.owner_id = c.author_user_id AND s.status = 'active'
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.media_assets ma ON ma.id = sf.avatar_media_id
    WHERE c.entity_type = p_entity_type
      AND c.entity_id = p_entity_id
      AND c.parent_comment_id IS NULL
      AND (c.status = 'published' OR c.replies_count > 0)
    ORDER BY c.is_pinned DESC, c.created_at DESC
    LIMIT v_safe_limit
    OFFSET v_safe_offset
  ) sub;

  RETURN jsonb_build_object(
    'entity_type', p_entity_type,
    'entity_id', p_entity_id,
    'total_count', v_total_published,
    'top_level_count', v_top_level_count,
    'has_more', (v_safe_offset + v_safe_limit < v_top_level_count),
    'comments', v_comments
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_listing_comments(text, uuid, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_listing_comments(text, uuid, integer, integer) TO anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_listing_comment(
  p_entity_type text,
  p_entity_id uuid,
  p_body text,
  p_parent_comment_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_clean_body text := regexp_replace(btrim(coalesce(p_body, '')), '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g');
  v_recent_count int := 0;
  v_comment public.listing_comments;
  v_seller_owner_id uuid;
  v_listing_title text;
  v_listing_slug text;
  v_actor_name text;
  v_parent public.listing_comments;
  v_action_url text;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Sign in to post a comment';
  END IF;

  IF p_entity_type NOT IN ('product', 'service') OR p_entity_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_ENTITY: Target must be a valid product or service';
  END IF;

  IF char_length(v_clean_body) < 1 OR char_length(v_clean_body) > 1500 THEN
    RAISE EXCEPTION 'INVALID_COMMENT_LENGTH: Comment must be between 1 and 1,500 characters';
  END IF;

  -- Lightweight anti-spam burst throttle (max 10 comments per minute per user)
  SELECT count(*) INTO v_recent_count
  FROM public.listing_comments
  WHERE author_user_id = v_user_id
    AND created_at > now() - interval '60 seconds';
  IF v_recent_count >= 10 THEN
    RAISE EXCEPTION 'RATE_LIMIT_EXCEEDED: Please wait a moment before posting another comment';
  END IF;

  -- Duplicate consecutive identical comment guard (within 15 seconds)
  IF EXISTS (
    SELECT 1 FROM public.listing_comments
    WHERE author_user_id = v_user_id
      AND entity_type = p_entity_type
      AND entity_id = p_entity_id
      AND coalesce(parent_comment_id, '00000000-0000-0000-0000-000000000000'::uuid) = coalesce(p_parent_comment_id, '00000000-0000-0000-0000-000000000000'::uuid)
      AND body = v_clean_body
      AND created_at > now() - interval '15 seconds'
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_COMMENT: You already posted that comment just now';
  END IF;

  IF p_entity_type = 'product' THEN
    SELECT l.seller_id, s.owner_id, l.title, l.slug
    INTO v_comment.seller_id, v_seller_owner_id, v_listing_title, v_listing_slug
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    WHERE l.id = p_entity_id AND l.status = 'published' AND s.status = 'active';
    v_action_url := '/p/' || coalesce(v_listing_slug, '') ;
  ELSE
    SELECT sv.seller_id, s.owner_id, sv.title, sv.slug
    INTO v_comment.seller_id, v_seller_owner_id, v_listing_title, v_listing_slug
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    WHERE sv.id = p_entity_id AND sv.status = 'published' AND s.status = 'active';
    v_action_url := '/service/' || coalesce(v_listing_slug, '');
  END IF;

  IF v_seller_owner_id IS NULL THEN
    RAISE EXCEPTION 'ENTITY_NOT_AVAILABLE: This listing is no longer active';
  END IF;

  IF p_parent_comment_id IS NOT NULL THEN
    SELECT * INTO v_parent FROM public.listing_comments WHERE id = p_parent_comment_id;
  END IF;

  INSERT INTO public.listing_comments (
    entity_type,
    entity_id,
    seller_id,
    author_user_id,
    parent_comment_id,
    body,
    status
  ) VALUES (
    p_entity_type,
    p_entity_id,
    v_comment.seller_id,
    v_user_id,
    p_parent_comment_id,
    v_clean_body,
    'published'
  ) RETURNING * INTO v_comment;

  v_action_url := v_action_url || '?comment=' || v_comment.id::text;

  SELECT coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(p.display_name), ''), 'A Zitro Member')
  INTO v_actor_name
  FROM public.profiles p
  LEFT JOIN public.sellers s ON s.owner_id = p.id
  LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
  WHERE p.id = v_user_id
  LIMIT 1;

  -- Notification dispatch: never notify yourself
  IF p_parent_comment_id IS NULL THEN
    IF v_seller_owner_id <> v_user_id THEN
      PERFORM public.emit_user_notification(
        v_seller_owner_id,
        'listing_comment',
        'comments',
        v_actor_name || ' commented on ' || left(v_listing_title, 48),
        left(v_clean_body, 140),
        v_user_id,
        'listing_comment',
        v_comment.id,
        p_entity_type,
        p_entity_id,
        v_comment.id,
        v_action_url,
        false,
        jsonb_build_object(
          'listing_title', v_listing_title,
          'listing_slug', v_listing_slug,
          'actor_name', v_actor_name
        ),
        'notif_comment_' || v_comment.id::text
      );
    END IF;
  ELSE
    -- Notify parent comment author if distinct from reply author
    IF v_parent.author_user_id IS NOT NULL AND v_parent.author_user_id <> v_user_id THEN
      PERFORM public.emit_user_notification(
        v_parent.author_user_id,
        'comment_reply',
        'comments',
        v_actor_name || ' replied to your comment on ' || left(v_listing_title, 44),
        left(v_clean_body, 140),
        v_user_id,
        'listing_comment',
        v_comment.id,
        p_entity_type,
        p_entity_id,
        v_comment.id,
        v_action_url,
        false,
        jsonb_build_object(
          'listing_title', v_listing_title,
          'listing_slug', v_listing_slug,
          'parent_comment_id', p_parent_comment_id,
          'actor_name', v_actor_name
        ),
        'notif_reply_parent_' || v_comment.id::text
      );
    END IF;

    -- Also notify listing seller if distinct from both reply author and parent comment author
    IF v_seller_owner_id <> v_user_id AND v_seller_owner_id IS DISTINCT FROM v_parent.author_user_id THEN
      PERFORM public.emit_user_notification(
        v_seller_owner_id,
        'listing_comment',
        'comments',
        v_actor_name || ' replied on ' || left(v_listing_title, 48),
        left(v_clean_body, 140),
        v_user_id,
        'listing_comment',
        v_comment.id,
        p_entity_type,
        p_entity_id,
        v_comment.id,
        v_action_url,
        false,
        jsonb_build_object(
          'listing_title', v_listing_title,
          'listing_slug', v_listing_slug,
          'parent_comment_id', p_parent_comment_id,
          'actor_name', v_actor_name
        ),
        'notif_reply_seller_' || v_comment.id::text
      );
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'comment_id', v_comment.id,
    'entity_type', v_comment.entity_type,
    'entity_id', v_comment.entity_id,
    'parent_comment_id', v_comment.parent_comment_id,
    'created_at', v_comment.created_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_listing_comment(text, uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_listing_comment(text, uuid, text, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.edit_listing_comment(
  p_comment_id uuid,
  p_body text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_comment public.listing_comments;
  v_clean_body text := regexp_replace(btrim(coalesce(p_body, '')), '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g');
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Authentication required';
  END IF;

  IF char_length(v_clean_body) < 1 OR char_length(v_clean_body) > 1500 THEN
    RAISE EXCEPTION 'INVALID_COMMENT_LENGTH: Comment must be between 1 and 1,500 characters';
  END IF;

  SELECT * INTO v_comment FROM public.listing_comments WHERE id = p_comment_id FOR UPDATE;
  IF v_comment.id IS NULL THEN
    RAISE EXCEPTION 'COMMENT_NOT_FOUND';
  END IF;

  IF v_comment.author_user_id <> v_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN: Only the comment author can edit this comment';
  END IF;

  IF v_comment.status <> 'published' THEN
    RAISE EXCEPTION 'COMMENT_UNAVAILABLE: Removed or moderated comments cannot be edited';
  END IF;

  UPDATE public.listing_comments
  SET body = v_clean_body,
      edited_at = now(),
      updated_at = now()
  WHERE id = v_comment.id
  RETURNING * INTO v_comment;

  RETURN jsonb_build_object(
    'success', true,
    'comment_id', v_comment.id,
    'body', v_comment.body,
    'edited_at', v_comment.edited_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.edit_listing_comment(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.edit_listing_comment(uuid, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.delete_listing_comment(
  p_comment_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_comment public.listing_comments;
  v_next_status text;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Authentication required';
  END IF;

  SELECT * INTO v_comment FROM public.listing_comments WHERE id = p_comment_id FOR UPDATE;
  IF v_comment.id IS NULL THEN
    RAISE EXCEPTION 'COMMENT_NOT_FOUND';
  END IF;

  IF v_comment.author_user_id <> v_user_id AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: You cannot delete another member''s comment';
  END IF;

  IF v_comment.status IN ('removed_by_author', 'removed_by_admin') THEN
    RETURN jsonb_build_object('success', true, 'comment_id', v_comment.id, 'status', v_comment.status);
  END IF;

  v_next_status := CASE
    WHEN v_comment.author_user_id = v_user_id THEN 'removed_by_author'
    ELSE 'removed_by_admin'
  END;

  UPDATE public.listing_comments
  SET status = v_next_status,
      moderated_by = CASE WHEN v_next_status = 'removed_by_admin' THEN v_user_id ELSE moderated_by END,
      moderated_at = CASE WHEN v_next_status = 'removed_by_admin' THEN now() ELSE moderated_at END,
      updated_at = now()
  WHERE id = v_comment.id
  RETURNING * INTO v_comment;

  RETURN jsonb_build_object('success', true, 'comment_id', v_comment.id, 'status', v_comment.status);
END;
$$;

REVOKE ALL ON FUNCTION public.delete_listing_comment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_listing_comment(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.report_listing_comment(
  p_comment_id uuid,
  p_reason_category text,
  p_details text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_comment public.listing_comments;
  v_report public.listing_comment_reports;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Sign in to report comments';
  END IF;

  SELECT * INTO v_comment FROM public.listing_comments WHERE id = p_comment_id;
  IF v_comment.id IS NULL OR v_comment.status <> 'published' THEN
    RAISE EXCEPTION 'COMMENT_NOT_FOUND: Comment is not available';
  END IF;

  IF v_comment.author_user_id = v_user_id THEN
    RAISE EXCEPTION 'INVALID_REPORT: You cannot report your own comment';
  END IF;

  IF p_reason_category NOT IN ('spam', 'harassment', 'scam', 'inappropriate', 'misleading', 'other') THEN
    RAISE EXCEPTION 'INVALID_REASON_CATEGORY';
  END IF;

  INSERT INTO public.listing_comment_reports (
    comment_id,
    reporter_user_id,
    reason_category,
    details
  ) VALUES (
    p_comment_id,
    v_user_id,
    p_reason_category,
    nullif(left(btrim(coalesce(p_details, '')), 600), '')
  )
  ON CONFLICT (comment_id, reporter_user_id) DO NOTHING
  RETURNING * INTO v_report;

  IF v_report.id IS NULL THEN
    RETURN jsonb_build_object('success', true, 'already_reported', true);
  END IF;

  RETURN jsonb_build_object('success', true, 'already_reported', false, 'report_id', v_report.id);
END;
$$;

REVOKE ALL ON FUNCTION public.report_listing_comment(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.report_listing_comment(uuid, text, text) TO authenticated, service_role;

-- ============================================================================
-- 6. WORKSTREAM B: ATOMIC, IDEMPOTENT COMMENT COIN GIFTING RPC
-- ============================================================================

CREATE OR REPLACE FUNCTION public.send_comment_coin_gift(
  p_comment_id uuid,
  p_coin_amount bigint,
  p_idempotency_key text,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_sender_id uuid := auth.uid();
  v_clean_key text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  v_clean_note text := nullif(left(regexp_replace(btrim(coalesce(p_note, '')), '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g'), 200), '');
  v_existing public.coin_gifts;
  v_comment public.listing_comments;
  v_sender_wallet public.wallets;
  v_recipient_wallet public.wallets;
  v_first_id uuid;
  v_second_id uuid;
  v_spendable bigint;
  v_tx_sent public.coin_transactions;
  v_tx_received public.coin_transactions;
  v_gift public.coin_gifts;
  v_sender_name text;
  v_recipient_name text;
  v_listing_title text;
  v_listing_slug text;
  v_action_url text;
  v_daily_count int := 0;
BEGIN
  IF v_sender_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Sign in to send Zitro Coins';
  END IF;

  IF v_clean_key IS NULL OR char_length(v_clean_key) < 8 THEN
    RAISE EXCEPTION 'INVALID_IDEMPOTENCY_KEY: Valid request key required';
  END IF;

  IF p_coin_amount IS NULL OR p_coin_amount < 1 OR p_coin_amount > 50000 THEN
    RAISE EXCEPTION 'INVALID_GIFT_AMOUNT: Gift amount must be between 1 and 50,000 Zitro Coins';
  END IF;

  -- Idempotency fast check before taking wallet locks
  SELECT * INTO v_existing FROM public.coin_gifts WHERE idempotency_key = v_clean_key;
  IF v_existing.id IS NOT NULL THEN
    IF v_existing.sender_user_id <> v_sender_id THEN
      RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: Request key belongs to another transaction';
    END IF;
    SELECT balance - reserved_balance INTO v_spendable FROM public.wallets WHERE user_id = v_sender_id;
    RETURN jsonb_build_object(
      'success', true,
      'idempotent', true,
      'gift_id', v_existing.id,
      'comment_id', v_existing.comment_id,
      'coin_amount', v_existing.coin_amount,
      'sender_transaction_id', v_existing.sender_transaction_id,
      'sender_spendable_balance', coalesce(v_spendable, 0)
    );
  END IF;

  SELECT * INTO v_comment FROM public.listing_comments WHERE id = p_comment_id FOR UPDATE;
  IF v_comment.id IS NULL OR v_comment.status <> 'published' THEN
    RAISE EXCEPTION 'COMMENT_UNAVAILABLE: Target comment is not available for gifting';
  END IF;

  IF v_comment.author_user_id = v_sender_id THEN
    RAISE EXCEPTION 'SELF_GIFT_FORBIDDEN: You cannot send a coin gift to your own comment';
  END IF;

  -- Verify listing is still active & resolve title/slug for notification link
  IF v_comment.entity_type = 'product' THEN
    SELECT l.title, l.slug INTO v_listing_title, v_listing_slug
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    WHERE l.id = v_comment.entity_id AND l.status = 'published' AND s.status = 'active';
    v_action_url := '/p/' || coalesce(v_listing_slug, '') || '?comment=' || v_comment.id::text;
  ELSE
    SELECT sv.title, sv.slug INTO v_listing_title, v_listing_slug
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    WHERE sv.id = v_comment.entity_id AND sv.status = 'published' AND s.status = 'active';
    v_action_url := '/service/' || coalesce(v_listing_slug, '') || '?comment=' || v_comment.id::text;
  END IF;

  IF v_listing_slug IS NULL THEN
    RAISE EXCEPTION 'LISTING_UNAVAILABLE: Target listing is no longer published';
  END IF;

  -- Daily gift frequency guard against scripted wallet drain/abuse
  SELECT count(*) INTO v_daily_count
  FROM public.coin_gifts
  WHERE sender_user_id = v_sender_id
    AND created_at > now() - interval '24 hours';
  IF v_daily_count >= 100 THEN
    RAISE EXCEPTION 'GIFT_RATE_LIMIT: Daily gifting limit reached';
  END IF;

  -- Ensure both wallets exist cleanly before locking in deterministic UUID order (prevents deadlocks)
  INSERT INTO public.wallets (user_id) VALUES (v_sender_id) ON CONFLICT (user_id) DO NOTHING;
  INSERT INTO public.wallets (user_id) VALUES (v_comment.author_user_id) ON CONFLICT (user_id) DO NOTHING;

  IF v_sender_id < v_comment.author_user_id THEN
    v_first_id := v_sender_id;
    v_second_id := v_comment.author_user_id;
  ELSE
    v_first_id := v_comment.author_user_id;
    v_second_id := v_sender_id;
  END IF;

  PERFORM 1 FROM public.wallets WHERE user_id = v_first_id FOR UPDATE;
  PERFORM 1 FROM public.wallets WHERE user_id = v_second_id FOR UPDATE;

  SELECT * INTO v_sender_wallet FROM public.wallets WHERE user_id = v_sender_id;
  SELECT * INTO v_recipient_wallet FROM public.wallets WHERE user_id = v_comment.author_user_id;

  IF v_sender_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'SENDER_WALLET_INACTIVE: Your wallet is currently %', v_sender_wallet.status;
  END IF;
  IF v_recipient_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'RECIPIENT_WALLET_INACTIVE: Recipient wallet cannot receive gifts right now';
  END IF;

  v_spendable := v_sender_wallet.balance - v_sender_wallet.reserved_balance;
  IF v_spendable < p_coin_amount THEN
    RAISE EXCEPTION 'INSUFFICIENT_COINS: You have % spendable Coins, needed %', v_spendable, p_coin_amount;
  END IF;

  SELECT coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(p.display_name), ''), 'Zitro Member')
  INTO v_sender_name
  FROM public.profiles p
  LEFT JOIN public.sellers s ON s.owner_id = p.id
  LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
  WHERE p.id = v_sender_id
  LIMIT 1;

  SELECT coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(p.display_name), ''), 'Zitro Member')
  INTO v_recipient_name
  FROM public.profiles p
  LEFT JOIN public.sellers s ON s.owner_id = p.id
  LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
  WHERE p.id = v_comment.author_user_id
  LIMIT 1;

  -- Re-check idempotency inside lock window just in case of concurrent retry
  SELECT * INTO v_existing FROM public.coin_gifts WHERE idempotency_key = v_clean_key;
  IF v_existing.id IS NOT NULL THEN
    RETURN jsonb_build_object(
      'success', true,
      'idempotent', true,
      'gift_id', v_existing.id,
      'comment_id', v_existing.comment_id,
      'coin_amount', v_existing.coin_amount,
      'sender_transaction_id', v_existing.sender_transaction_id,
      'sender_spendable_balance', v_spendable
    );
  END IF;

  -- 1. Post Sender Debit Transaction (user_id = sender, beneficiary_user_id = NULL so recipient does not see sender's 'gift_sent' row twice)
  INSERT INTO public.coin_transactions (
    transaction_type,
    user_id,
    beneficiary_user_id,
    amount,
    status,
    idempotency_key,
    reference,
    metadata
  ) VALUES (
    'gift_sent',
    v_sender_id,
    NULL,
    p_coin_amount,
    'completed',
    v_clean_key || ':sent',
    'Coin Gift to ' || coalesce(v_recipient_name, 'Zitro Member'),
    jsonb_build_object(
      'gift_context', CASE WHEN v_comment.parent_comment_id IS NULL THEN 'listing_comment' ELSE 'comment_reply' END,
      'entity_type', v_comment.entity_type,
      'entity_id', v_comment.entity_id,
      'listing_title', v_listing_title,
      'listing_slug', v_listing_slug,
      'comment_id', v_comment.id,
      'recipient_user_id', v_comment.author_user_id,
      'recipient_display_name', v_recipient_name,
      'note', v_clean_note
    )
  ) RETURNING * INTO v_tx_sent;

  -- Ledger pair 1: Debit sender user_wallet, Credit clearing escrow_reserve
  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_tx_sent.id, 'user_wallet', v_sender_wallet.id, v_sender_id, 'debit', p_coin_amount),
    (v_tx_sent.id, 'escrow_reserve', NULL, NULL, 'credit', p_coin_amount);

  -- 2. Post Recipient Credit Transaction (user_id = recipient AND beneficiary_user_id = recipient so get_wallet_summary & RLS queries stay exact)
  INSERT INTO public.coin_transactions (
    transaction_type,
    user_id,
    beneficiary_user_id,
    amount,
    status,
    idempotency_key,
    reference,
    metadata
  ) VALUES (
    'gift_received',
    v_comment.author_user_id,
    v_comment.author_user_id,
    p_coin_amount,
    'completed',
    v_clean_key || ':received',
    'Coin Gift from ' || coalesce(v_sender_name, 'Zitro Member'),
    jsonb_build_object(
      'gift_context', CASE WHEN v_comment.parent_comment_id IS NULL THEN 'listing_comment' ELSE 'comment_reply' END,
      'entity_type', v_comment.entity_type,
      'entity_id', v_comment.entity_id,
      'listing_title', v_listing_title,
      'listing_slug', v_listing_slug,
      'comment_id', v_comment.id,
      'sender_user_id', v_sender_id,
      'sender_display_name', v_sender_name,
      'note', v_clean_note
    )
  ) RETURNING * INTO v_tx_received;

  -- Ledger pair 2: Debit clearing escrow_reserve, Credit recipient user_wallet
  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_tx_received.id, 'escrow_reserve', NULL, NULL, 'debit', p_coin_amount),
    (v_tx_received.id, 'user_wallet', v_recipient_wallet.id, v_comment.author_user_id, 'credit', p_coin_amount);

  -- 3. Update both wallet balances atomically
  UPDATE public.wallets
  SET balance = balance - p_coin_amount,
      updated_at = now()
  WHERE id = v_sender_wallet.id;

  UPDATE public.wallets
  SET balance = balance + p_coin_amount,
      updated_at = now()
  WHERE id = v_recipient_wallet.id;

  -- 4. Record domain coin_gifts row
  INSERT INTO public.coin_gifts (
    gift_context,
    entity_type,
    entity_id,
    comment_id,
    sender_user_id,
    recipient_user_id,
    coin_amount,
    note,
    sender_transaction_id,
    recipient_transaction_id,
    idempotency_key,
    status
  ) VALUES (
    CASE WHEN v_comment.parent_comment_id IS NULL THEN 'listing_comment' ELSE 'comment_reply' END,
    v_comment.entity_type,
    v_comment.entity_id,
    v_comment.id,
    v_sender_id,
    v_comment.author_user_id,
    p_coin_amount,
    v_clean_note,
    v_tx_sent.id,
    v_tx_received.id,
    v_clean_key,
    'completed'
  ) RETURNING * INTO v_gift;

  -- 5. Update comment gift aggregate counters
  UPDATE public.listing_comments
  SET gift_coins_total = gift_coins_total + p_coin_amount,
      gift_count = gift_count + 1,
      updated_at = now()
  WHERE id = v_comment.id;

  -- 6. Privacy-safe real-time gift notification to recipient (no balance figures exposed!)
  PERFORM public.emit_user_notification(
    v_comment.author_user_id,
    'coin_gift_received',
    'gifts',
    v_sender_name || ' gifted you ' || p_coin_amount::text || ' Zitro Coins',
    coalesce('"' || v_clean_note || '" — on ' || left(v_listing_title, 48), 'Appreciation gift on your comment in ' || left(v_listing_title, 48)),
    v_sender_id,
    'coin_gift',
    v_gift.id,
    v_comment.entity_type,
    v_comment.entity_id,
    v_comment.id,
    v_action_url,
    false,
    jsonb_build_object(
      'coin_amount', p_coin_amount,
      'sender_name', v_sender_name,
      'listing_title', v_listing_title,
      'listing_slug', v_listing_slug
    ),
    'notif_gift_' || v_gift.id::text
  );

  RETURN jsonb_build_object(
    'success', true,
    'idempotent', false,
    'gift_id', v_gift.id,
    'comment_id', v_gift.comment_id,
    'coin_amount', v_gift.coin_amount,
    'sender_transaction_id', v_gift.sender_transaction_id,
    'sender_spendable_balance', (v_spendable - p_coin_amount)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.send_comment_coin_gift(uuid, bigint, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_comment_coin_gift(uuid, bigint, text, text) TO authenticated, service_role;

-- ============================================================================
-- 7. WORKSTREAM B: USER NOTIFICATION & PREFERENCES RPCS
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_my_notification_preferences()
RETURNS public.notification_preferences
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_prefs public.notification_preferences;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Authentication required';
  END IF;

  INSERT INTO public.notification_preferences (user_id)
  VALUES (v_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  SELECT * INTO v_prefs FROM public.notification_preferences WHERE user_id = v_user_id;
  RETURN v_prefs;
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_notification_preferences() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_notification_preferences() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.update_notification_preferences(
  p_comments_enabled boolean DEFAULT NULL,
  p_replies_enabled boolean DEFAULT NULL,
  p_gifts_enabled boolean DEFAULT NULL,
  p_referral_updates_enabled boolean DEFAULT NULL,
  p_system_alerts_enabled boolean DEFAULT NULL
)
RETURNS public.notification_preferences
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_prefs public.notification_preferences;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Authentication required';
  END IF;

  INSERT INTO public.notification_preferences (user_id)
  VALUES (v_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  UPDATE public.notification_preferences
  SET comments_enabled = coalesce(p_comments_enabled, comments_enabled),
      replies_enabled = coalesce(p_replies_enabled, replies_enabled),
      gifts_enabled = coalesce(p_gifts_enabled, gifts_enabled),
      referral_updates_enabled = coalesce(p_referral_updates_enabled, referral_updates_enabled),
      system_alerts_enabled = coalesce(p_system_alerts_enabled, system_alerts_enabled),
      updated_at = now()
  WHERE user_id = v_user_id
  RETURNING * INTO v_prefs;

  RETURN v_prefs;
END;
$$;

REVOKE ALL ON FUNCTION public.update_notification_preferences(boolean, boolean, boolean, boolean, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_notification_preferences(boolean, boolean, boolean, boolean, boolean) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_my_notifications(
  p_category text DEFAULT 'all',
  p_unread_only boolean DEFAULT false,
  p_limit integer DEFAULT 30,
  p_offset integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_safe_limit integer := greatest(1, least(coalesce(p_limit, 30), 100));
  v_safe_offset integer := greatest(0, coalesce(p_offset, 0));
  v_cat text := CASE WHEN p_category IN ('all', 'comments', 'gifts', 'zitro') THEN p_category ELSE 'all' END;
  v_unread_total integer := 0;
  v_unread_comments integer := 0;
  v_unread_gifts integer := 0;
  v_unread_zitro integer := 0;
  v_items jsonb := '[]'::jsonb;
  v_matching_total integer := 0;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Authentication required';
  END IF;

  SELECT
    count(*) FILTER (WHERE read_at IS NULL),
    count(*) FILTER (WHERE read_at IS NULL AND category = 'comments'),
    count(*) FILTER (WHERE read_at IS NULL AND category = 'gifts'),
    count(*) FILTER (WHERE read_at IS NULL AND category = 'zitro')
  INTO v_unread_total, v_unread_comments, v_unread_gifts, v_unread_zitro
  FROM public.notifications
  WHERE user_id = v_user_id;

  SELECT count(*) INTO v_matching_total
  FROM public.notifications n
  WHERE n.user_id = v_user_id
    AND (v_cat = 'all' OR n.category = v_cat)
    AND (NOT coalesce(p_unread_only, false) OR n.read_at IS NULL);

  SELECT coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_items
  FROM (
    SELECT
      n.id,
      n.type,
      n.category,
      n.title,
      n.body,
      n.actor_id,
      CASE
        WHEN n.actor_id IS NULL THEN NULL
        ELSE coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(ap.display_name), ''), 'Zitro Member')
      END AS actor_display_name,
      ma.storage_path AS actor_avatar_path,
      n.source_type,
      n.source_id,
      n.entity_type,
      n.entity_id,
      n.listing_type,
      n.listing_id,
      n.comment_id,
      n.action_url,
      n.is_mandatory,
      n.metadata,
      n.read_at,
      n.created_at
    FROM public.notifications n
    LEFT JOIN public.profiles ap ON ap.id = n.actor_id
    LEFT JOIN public.sellers s ON s.owner_id = n.actor_id AND s.status = 'active'
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.media_assets ma ON ma.id = sf.avatar_media_id
    WHERE n.user_id = v_user_id
      AND (v_cat = 'all' OR n.category = v_cat)
      AND (NOT coalesce(p_unread_only, false) OR n.read_at IS NULL)
    ORDER BY n.created_at DESC
    LIMIT v_safe_limit
    OFFSET v_safe_offset
  ) t;

  RETURN jsonb_build_object(
    'unread_total', v_unread_total,
    'unread_by_category', jsonb_build_object(
      'comments', v_unread_comments,
      'gifts', v_unread_gifts,
      'zitro', v_unread_zitro
    ),
    'total', v_matching_total,
    'has_more', (v_safe_offset + v_safe_limit < v_matching_total),
    'notifications', v_items
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_notifications(text, boolean, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_notifications(text, boolean, integer, integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.mark_notification_read(p_notification_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_read_at timestamptz;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Authentication required';
  END IF;

  UPDATE public.notifications
  SET read_at = coalesce(read_at, now())
  WHERE id = p_notification_id AND user_id = v_user_id
  RETURNING read_at INTO v_read_at;

  RETURN jsonb_build_object('success', true, 'read_at', v_read_at);
END;
$$;

REVOKE ALL ON FUNCTION public.mark_notification_read(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_notification_read(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.mark_all_notifications_read(p_category text DEFAULT 'all')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_cat text := CASE WHEN p_category IN ('all', 'comments', 'gifts', 'zitro') THEN p_category ELSE 'all' END;
  v_count integer := 0;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Authentication required';
  END IF;

  WITH updated AS (
    UPDATE public.notifications
    SET read_at = now()
    WHERE user_id = v_user_id
      AND read_at IS NULL
      AND (v_cat = 'all' OR category = v_cat)
    RETURNING id
  )
  SELECT count(*) INTO v_count FROM updated;

  RETURN jsonb_build_object('success', true, 'marked_count', v_count);
END;
$$;

REVOKE ALL ON FUNCTION public.mark_all_notifications_read(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_all_notifications_read(text) TO authenticated, service_role;

-- ============================================================================
-- 8. WORKSTREAM B: ADMIN SOCIAL & GIFT MODERATION RPCS
-- ============================================================================

CREATE OR REPLACE FUNCTION public.admin_get_social_moderation_overview(
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_search text := nullif(btrim(coalesce(p_search, '')), '');
  v_limit integer := greatest(1, least(coalesce(p_limit, 50), 100));
  v_offset integer := greatest(0, coalesce(p_offset, 0));
  v_summary jsonb;
  v_reports jsonb := '[]'::jsonb;
  v_comments jsonb := '[]'::jsonb;
  v_gifts jsonb := '[]'::jsonb;
  v_notif_logs jsonb := '[]'::jsonb;
  v_audit_logs jsonb := '[]'::jsonb;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin authorization required';
  END IF;

  SELECT jsonb_build_object(
    'total_comments', (SELECT count(*) FROM public.listing_comments),
    'published_comments', (SELECT count(*) FROM public.listing_comments WHERE status = 'published'),
    'removed_or_hidden_comments', (SELECT count(*) FROM public.listing_comments WHERE status IN ('hidden', 'removed_by_admin', 'removed_by_author')),
    'open_reports', (SELECT count(*) FROM public.listing_comment_reports WHERE status = 'open'),
    'total_gifts_count', (SELECT count(*) FROM public.coin_gifts WHERE status = 'completed'),
    'total_gifts_coins', (SELECT coalesce(sum(coin_amount), 0) FROM public.coin_gifts WHERE status = 'completed'),
    'flagged_or_reversed_gifts', (SELECT count(*) FROM public.coin_gifts WHERE status IN ('flagged', 'reversed')),
    'notification_failures_or_skips', (SELECT count(*) FROM public.notification_delivery_logs WHERE status = 'failed')
  ) INTO v_summary;

  SELECT coalesce(jsonb_agg(row_to_json(r)), '[]'::jsonb)
  INTO v_reports
  FROM (
    SELECT
      cr.id,
      cr.comment_id,
      cr.reason_category,
      cr.details,
      cr.status,
      cr.resolution_note,
      cr.created_at,
      cr.reviewed_at,
      coalesce(rsf.display_name, rp.display_name, 'Member') AS reporter_name,
      c.entity_type,
      c.entity_id,
      c.body AS comment_body,
      c.status AS comment_status,
      coalesce(asf.display_name, ap.display_name, 'Member') AS author_name,
      coalesce(l.title, sv.title, 'Listing') AS listing_title,
      coalesce('/p/' || l.slug, '/service/' || sv.slug, '/activity') AS listing_path
    FROM public.listing_comment_reports cr
    JOIN public.profiles rp ON rp.id = cr.reporter_user_id
    LEFT JOIN public.sellers rsel ON rsel.owner_id = cr.reporter_user_id
    LEFT JOIN public.storefronts rsf ON rsf.seller_id = rsel.id
    JOIN public.listing_comments c ON c.id = cr.comment_id
    JOIN public.profiles ap ON ap.id = c.author_user_id
    LEFT JOIN public.sellers asel ON asel.owner_id = c.author_user_id
    LEFT JOIN public.storefronts asf ON asf.seller_id = asel.id
    LEFT JOIN public.listings l ON c.entity_type = 'product' AND l.id = c.entity_id
    LEFT JOIN public.services sv ON c.entity_type = 'service' AND sv.id = c.entity_id
    WHERE v_search IS NULL
       OR c.body ILIKE '%' || v_search || '%'
       OR coalesce(asf.display_name, ap.display_name, '') ILIKE '%' || v_search || '%'
       OR coalesce(rsf.display_name, rp.display_name, '') ILIKE '%' || v_search || '%'
    ORDER BY (cr.status = 'open') DESC, cr.created_at DESC
    LIMIT v_limit OFFSET v_offset
  ) r;

  SELECT coalesce(jsonb_agg(row_to_json(c_row)), '[]'::jsonb)
  INTO v_comments
  FROM (
    SELECT
      c.id,
      c.entity_type,
      c.entity_id,
      c.parent_comment_id,
      c.body,
      c.status,
      c.moderation_reason,
      c.gift_coins_total,
      c.gift_count,
      c.replies_count,
      c.created_at,
      coalesce(asf.display_name, ap.display_name, 'Member') AS author_name,
      coalesce(l.title, sv.title, 'Listing') AS listing_title,
      coalesce('/p/' || l.slug, '/service/' || sv.slug, '/activity') AS listing_path
    FROM public.listing_comments c
    JOIN public.profiles ap ON ap.id = c.author_user_id
    LEFT JOIN public.sellers asel ON asel.owner_id = c.author_user_id
    LEFT JOIN public.storefronts asf ON asf.seller_id = asel.id
    LEFT JOIN public.listings l ON c.entity_type = 'product' AND l.id = c.entity_id
    LEFT JOIN public.services sv ON c.entity_type = 'service' AND sv.id = c.entity_id
    WHERE v_search IS NULL
       OR c.body ILIKE '%' || v_search || '%'
       OR coalesce(asf.display_name, ap.display_name, '') ILIKE '%' || v_search || '%'
    ORDER BY c.created_at DESC
    LIMIT v_limit OFFSET v_offset
  ) c_row;

  SELECT coalesce(jsonb_agg(row_to_json(g_row)), '[]'::jsonb)
  INTO v_gifts
  FROM (
    SELECT
      g.id,
      g.gift_context,
      g.entity_type,
      g.entity_id,
      g.comment_id,
      g.coin_amount,
      g.note,
      g.status,
      g.reversal_reason,
      g.created_at,
      g.reversed_at,
      g.sender_transaction_id,
      g.recipient_transaction_id,
      coalesce(ssf.display_name, sp.display_name, 'Sender') AS sender_name,
      coalesce(rsf.display_name, rp.display_name, 'Recipient') AS recipient_name,
      coalesce(l.title, sv.title, 'Listing') AS listing_title,
      (
        SELECT count(*) FROM public.coin_gifts g2
        WHERE g2.sender_user_id = g.sender_user_id
          AND g2.recipient_user_id = g.recipient_user_id
          AND g2.created_at > g.created_at - interval '24 hours'
      ) AS pair_24h_count
    FROM public.coin_gifts g
    JOIN public.profiles sp ON sp.id = g.sender_user_id
    LEFT JOIN public.sellers ssel ON ssel.owner_id = g.sender_user_id
    LEFT JOIN public.storefronts ssf ON ssf.seller_id = ssel.id
    JOIN public.profiles rp ON rp.id = g.recipient_user_id
    LEFT JOIN public.sellers rsel ON rsel.owner_id = g.recipient_user_id
    LEFT JOIN public.storefronts rsf ON rsf.seller_id = rsel.id
    LEFT JOIN public.listings l ON g.entity_type = 'product' AND l.id = g.entity_id
    LEFT JOIN public.services sv ON g.entity_type = 'service' AND sv.id = g.entity_id
    WHERE v_search IS NULL
       OR coalesce(ssf.display_name, sp.display_name, '') ILIKE '%' || v_search || '%'
       OR coalesce(rsf.display_name, rp.display_name, '') ILIKE '%' || v_search || '%'
    ORDER BY g.created_at DESC
    LIMIT v_limit OFFSET v_offset
  ) g_row;

  SELECT coalesce(jsonb_agg(row_to_json(nl)), '[]'::jsonb)
  INTO v_notif_logs
  FROM (
    SELECT
      d.id,
      d.user_id,
      coalesce(p.display_name, 'User') AS user_name,
      d.notification_type,
      d.category,
      d.status,
      d.reason,
      d.created_at
    FROM public.notification_delivery_logs d
    LEFT JOIN public.profiles p ON p.id = d.user_id
    ORDER BY d.created_at DESC
    LIMIT 50
  ) nl;

  SELECT coalesce(jsonb_agg(row_to_json(al)), '[]'::jsonb)
  INTO v_audit_logs
  FROM (
    SELECT
      l.id,
      l.action,
      l.target_type,
      l.target_id,
      coalesce(p.display_name, 'Admin') AS actor_name,
      l.reason,
      l.created_at
    FROM public.social_moderation_audit_logs l
    LEFT JOIN public.profiles p ON p.id = l.actor_id
    ORDER BY l.created_at DESC
    LIMIT 50
  ) al;

  RETURN jsonb_build_object(
    'summary', v_summary,
    'reports', v_reports,
    'comments', v_comments,
    'gifts', v_gifts,
    'notification_logs', v_notif_logs,
    'audit_logs', v_audit_logs
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_social_moderation_overview(text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_social_moderation_overview(text, integer, integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_moderate_comment(
  p_comment_id uuid,
  p_action text,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_comment public.listing_comments;
  v_prev jsonb;
  v_next_status text;
  v_clean_reason text := btrim(coalesce(p_reason, ''));
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin authorization required';
  END IF;

  IF p_action NOT IN ('hide', 'remove', 'restore') THEN
    RAISE EXCEPTION 'INVALID_MODERATION_ACTION';
  END IF;

  IF char_length(v_clean_reason) < 3 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Provide a clear reason (at least 3 characters)';
  END IF;

  SELECT * INTO v_comment FROM public.listing_comments WHERE id = p_comment_id FOR UPDATE;
  IF v_comment.id IS NULL THEN
    RAISE EXCEPTION 'COMMENT_NOT_FOUND';
  END IF;

  v_prev := to_jsonb(v_comment);
  v_next_status := CASE p_action
    WHEN 'hide' THEN 'hidden'
    WHEN 'remove' THEN 'removed_by_admin'
    WHEN 'restore' THEN 'published'
  END;

  UPDATE public.listing_comments
  SET status = v_next_status,
      moderation_reason = CASE WHEN p_action = 'restore' THEN NULL ELSE v_clean_reason END,
      moderated_by = v_admin_id,
      moderated_at = now(),
      updated_at = now()
  WHERE id = v_comment.id
  RETURNING * INTO v_comment;

  IF p_action IN ('hide', 'remove') THEN
    UPDATE public.listing_comment_reports
    SET status = 'resolved_removed',
        reviewed_by = v_admin_id,
        reviewed_at = now(),
        resolution_note = v_clean_reason
    WHERE comment_id = v_comment.id AND status IN ('open', 'reviewing');

    -- Mandatory safety moderation notice to comment author
    PERFORM public.emit_user_notification(
      v_comment.author_user_id,
      'moderation',
      'zitro',
      'Your comment was moderated',
      'A moderator removed or hid your comment. Reason: ' || v_clean_reason,
      NULL,
      'listing_comment',
      v_comment.id,
      v_comment.entity_type,
      v_comment.entity_id,
      v_comment.id,
      '/activity',
      true,
      jsonb_build_object('action', p_action, 'reason', v_clean_reason),
      'notif_mod_' || v_comment.id::text || '_' || extract(epoch from now())::bigint::text
    );
  END IF;

  INSERT INTO public.social_moderation_audit_logs (
    actor_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_admin_id, v_comment.author_user_id),
    'comment_' || p_action,
    'listing_comment',
    v_comment.id,
    v_prev,
    to_jsonb(v_comment),
    v_clean_reason
  );

  RETURN jsonb_build_object('success', true, 'comment_id', v_comment.id, 'status', v_comment.status);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_moderate_comment(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_moderate_comment(uuid, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_resolve_comment_report(
  p_report_id uuid,
  p_decision text,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_report public.listing_comment_reports;
  v_clean_reason text := btrim(coalesce(p_reason, ''));
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin authorization required';
  END IF;

  IF p_decision NOT IN ('dismiss', 'remove_comment') THEN
    RAISE EXCEPTION 'INVALID_REPORT_DECISION';
  END IF;

  IF char_length(v_clean_reason) < 3 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;

  SELECT * INTO v_report FROM public.listing_comment_reports WHERE id = p_report_id FOR UPDATE;
  IF v_report.id IS NULL THEN
    RAISE EXCEPTION 'REPORT_NOT_FOUND';
  END IF;

  IF p_decision = 'remove_comment' THEN
    PERFORM public.admin_moderate_comment(v_report.comment_id, 'remove', v_clean_reason);
  ELSE
    UPDATE public.listing_comment_reports
    SET status = 'resolved_dismissed',
        reviewed_by = v_admin_id,
        reviewed_at = now(),
        resolution_note = v_clean_reason
    WHERE id = v_report.id;

    INSERT INTO public.social_moderation_audit_logs (
      actor_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      coalesce(v_admin_id, v_report.reporter_user_id),
      'report_dismissed',
      'listing_comment_report',
      v_report.id,
      to_jsonb(v_report),
      jsonb_build_object('status', 'resolved_dismissed'),
      v_clean_reason
    );
  END IF;

  RETURN jsonb_build_object('success', true, 'report_id', v_report.id);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_resolve_comment_report(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_resolve_comment_report(uuid, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_reverse_coin_gift(
  p_gift_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_gift public.coin_gifts;
  v_first_id uuid;
  v_second_id uuid;
  v_rec_wallet public.wallets;
  v_snd_wallet public.wallets;
  v_rec_spendable bigint;
  v_rev_debit_tx public.coin_transactions;
  v_rev_credit_tx public.coin_transactions;
  v_clean_reason text := btrim(coalesce(p_reason, ''));
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin authorization required';
  END IF;

  IF char_length(v_clean_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Reversal reason must be at least 5 characters';
  END IF;

  SELECT * INTO v_gift FROM public.coin_gifts WHERE id = p_gift_id FOR UPDATE;
  IF v_gift.id IS NULL THEN
    RAISE EXCEPTION 'GIFT_NOT_FOUND';
  END IF;

  IF v_gift.status = 'reversed' THEN
    RAISE EXCEPTION 'GIFT_ALREADY_REVERSED';
  END IF;

  IF v_gift.sender_user_id < v_gift.recipient_user_id THEN
    v_first_id := v_gift.sender_user_id;
    v_second_id := v_gift.recipient_user_id;
  ELSE
    v_first_id := v_gift.recipient_user_id;
    v_second_id := v_gift.sender_user_id;
  END IF;

  PERFORM 1 FROM public.wallets WHERE user_id = v_first_id FOR UPDATE;
  PERFORM 1 FROM public.wallets WHERE user_id = v_second_id FOR UPDATE;

  SELECT * INTO v_rec_wallet FROM public.wallets WHERE user_id = v_gift.recipient_user_id;
  SELECT * INTO v_snd_wallet FROM public.wallets WHERE user_id = v_gift.sender_user_id;

  v_rec_spendable := v_rec_wallet.balance - v_rec_wallet.reserved_balance;
  IF v_rec_spendable < v_gift.coin_amount THEN
    RAISE EXCEPTION 'RECIPIENT_INSUFFICIENT_SPENDABLE_COINS: Recipient spendable balance (%) is less than gift amount (%)', v_rec_spendable, v_gift.coin_amount;
  END IF;

  INSERT INTO public.coin_transactions (
    transaction_type, user_id, amount, status, idempotency_key, reference, reversal_of_transaction_id, metadata
  ) VALUES (
    'reversal',
    v_gift.recipient_user_id,
    v_gift.coin_amount,
    'completed',
    'gift_rev_debit_' || v_gift.id::text,
    'Coin Gift Reversal: ' || v_clean_reason,
    v_gift.recipient_transaction_id,
    jsonb_build_object('gift_id', v_gift.id, 'reason', v_clean_reason)
  ) RETURNING * INTO v_rev_debit_tx;

  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_rev_debit_tx.id, 'user_wallet', v_rec_wallet.id, v_gift.recipient_user_id, 'debit', v_gift.coin_amount),
    (v_rev_debit_tx.id, 'escrow_reserve', NULL, NULL, 'credit', v_gift.coin_amount);

  INSERT INTO public.coin_transactions (
    transaction_type, user_id, beneficiary_user_id, amount, status, idempotency_key, reference, reversal_of_transaction_id, metadata
  ) VALUES (
    'refund',
    v_gift.sender_user_id,
    v_gift.sender_user_id,
    v_gift.coin_amount,
    'completed',
    'gift_rev_refund_' || v_gift.id::text,
    'Coin Gift Refunded: ' || v_clean_reason,
    v_gift.sender_transaction_id,
    jsonb_build_object('gift_id', v_gift.id, 'reason', v_clean_reason)
  ) RETURNING * INTO v_rev_credit_tx;

  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_rev_credit_tx.id, 'escrow_reserve', NULL, NULL, 'debit', v_gift.coin_amount),
    (v_rev_credit_tx.id, 'user_wallet', v_snd_wallet.id, v_gift.sender_user_id, 'credit', v_gift.coin_amount);

  UPDATE public.wallets SET balance = balance - v_gift.coin_amount, updated_at = now() WHERE id = v_rec_wallet.id;
  UPDATE public.wallets SET balance = balance + v_gift.coin_amount, updated_at = now() WHERE id = v_snd_wallet.id;

  UPDATE public.coin_gifts
  SET status = 'reversed',
      reversal_transaction_id = v_rev_debit_tx.id,
      reversed_by = v_admin_id,
      reversal_reason = v_clean_reason,
      reversed_at = now()
  WHERE id = v_gift.id;

  UPDATE public.listing_comments
  SET gift_coins_total = greatest(0, gift_coins_total - v_gift.coin_amount),
      gift_count = greatest(0, gift_count - 1),
      updated_at = now()
  WHERE id = v_gift.comment_id;

  INSERT INTO public.social_moderation_audit_logs (
    actor_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_admin_id, v_gift.sender_user_id),
    'coin_gift_reversed',
    'coin_gift',
    v_gift.id,
    to_jsonb(v_gift),
    jsonb_build_object('status', 'reversed', 'debit_tx', v_rev_debit_tx.id, 'credit_tx', v_rev_credit_tx.id),
    v_clean_reason
  );

  PERFORM public.emit_user_notification(
    v_gift.recipient_user_id,
    'wallet_reversal',
    'zitro',
    'Coin gift reversed',
    v_gift.coin_amount::text || ' Zitro Coins from a gift were reversed. Reason: ' || v_clean_reason,
    NULL,
    'coin_gift',
    v_gift.id,
    NULL, NULL, NULL,
    '/wallet',
    true,
    jsonb_build_object('coin_amount', v_gift.coin_amount),
    'notif_gift_rev_rec_' || v_gift.id::text
  );

  PERFORM public.emit_user_notification(
    v_gift.sender_user_id,
    'wallet_credit',
    'zitro',
    'Coin gift refunded to your wallet',
    v_gift.coin_amount::text || ' Zitro Coins were refunded to your wallet.',
    NULL,
    'coin_gift',
    v_gift.id,
    NULL, NULL, NULL,
    '/wallet',
    true,
    jsonb_build_object('coin_amount', v_gift.coin_amount),
    'notif_gift_rev_snd_' || v_gift.id::text
  );

  RETURN jsonb_build_object('success', true, 'gift_id', v_gift.id, 'reversal_tx_id', v_rev_debit_tx.id, 'refund_tx_id', v_rev_credit_tx.id);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_reverse_coin_gift(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reverse_coin_gift(uuid, text) TO authenticated, service_role;

-- ============================================================================
-- 9. WORKSTREAM A: IMPROVED REFERRAL DASHBOARD CLARITY (PRESERVING COMPATIBILITY)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_my_referral_dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_identity jsonb;
  v_seller public.sellers;
  v_my_attr public.referral_attributions;
  v_referrer_name text;
  v_total_registered int := 0;
  v_profile_completed int := 0;
  v_six_products int := 0;
  v_subscribed int := 0;
  v_total_earned bigint := 0;
  v_pending_coins bigint := 0;
  v_credited_count int := 0;
  v_referred_users jsonb := '[]'::jsonb;
  v_reward_history jsonb := '[]'::jsonb;
  v_my_milestones jsonb := '[]'::jsonb;
  v_enabled_rules jsonb := '[]'::jsonb;
  v_product_threshold int := 6;
  v_free_limit int := 6;
  v_my_pub_products int := 0;
  v_has_display_name boolean := false;
  v_profile_completed_ok boolean := false;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Authentication required';
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  v_identity := public.get_or_create_referral_identity(v_user_id);

  PERFORM public.evaluate_profile_completion_milestone(v_user_id);
  SELECT EXISTS (
    SELECT 1 FROM public.profiles p WHERE p.id = v_user_id AND nullif(btrim(p.display_name), '') IS NOT NULL
  ) INTO v_has_display_name;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id;
  IF v_seller.id IS NOT NULL THEN
    PERFORM public.evaluate_product_onboarding_milestone(v_seller.id);
    SELECT count(DISTINCT l.id) INTO v_my_pub_products
    FROM public.listings l
    WHERE l.seller_id = v_seller.id
      AND l.status = 'published'
      AND coalesce(l.amount, l.price_ngn, 0) > 0
      AND EXISTS (SELECT 1 FROM public.listing_media lm WHERE lm.listing_id = l.id AND lm.role = 'primary');
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.referral_milestones rm
    WHERE rm.referred_user_id = v_user_id
      AND rm.milestone_key = 'profile_completed'
      AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
  ) INTO v_profile_completed_ok;

  SELECT count(*) INTO v_total_registered
  FROM public.referral_attributions
  WHERE referrer_user_id = v_user_id AND attribution_state IN ('accepted', 'verified');

  SELECT count(*) INTO v_profile_completed
  FROM public.referral_milestones rm
  JOIN public.referral_attributions ra ON ra.referred_user_id = rm.referred_user_id
  WHERE ra.referrer_user_id = v_user_id
    AND rm.milestone_key = 'profile_completed'
    AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review');

  SELECT count(*) INTO v_six_products
  FROM public.referral_milestones rm
  JOIN public.referral_attributions ra ON ra.referred_user_id = rm.referred_user_id
  WHERE ra.referrer_user_id = v_user_id
    AND rm.milestone_key = 'onboarding_6_products'
    AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review');

  SELECT count(*) INTO v_subscribed
  FROM public.referral_milestones rm
  JOIN public.referral_attributions ra ON ra.referred_user_id = rm.referred_user_id
  WHERE ra.referrer_user_id = v_user_id
    AND rm.milestone_key = 'subscription_confirmed'
    AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review');

  SELECT
    coalesce(sum(coin_amount) FILTER (WHERE status = 'credited'), 0),
    coalesce(sum(coin_amount) FILTER (WHERE status IN ('pending', 'under_review')), 0),
    count(*) FILTER (WHERE status = 'credited')
  INTO v_total_earned, v_pending_coins, v_credited_count
  FROM public.referral_rewards
  WHERE recipient_user_id = v_user_id;

  SELECT coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_referred_users
  FROM (
    SELECT
      ra.id AS attribution_id,
      coalesce(sf.display_name, p.display_name, 'Zitro Market User') AS display_name,
      s.mode AS seller_mode,
      ra.registered_at,
      ra.attribution_method,
      coalesce((
        SELECT rm.milestone_key
        FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
        ORDER BY CASE rm.milestone_key
          WHEN 'subscription_confirmed' THEN 4
          WHEN 'onboarding_6_products' THEN 3
          WHEN 'profile_completed' THEN 2
          WHEN 'registered' THEN 1
          ELSE 0 END DESC
        LIMIT 1
      ), 'registered') AS highest_milestone,
      coalesce((
        SELECT rm.progress_count FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id AND rm.milestone_key = 'onboarding_6_products'
        LIMIT 1
      ), 0) AS product_progress,
      coalesce((
        SELECT rm.threshold_count FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id AND rm.milestone_key = 'onboarding_6_products'
        LIMIT 1
      ), 6) AS product_threshold,
      EXISTS (
        SELECT 1 FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.milestone_key = 'profile_completed'
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
      ) AS profile_completed,
      EXISTS (
        SELECT 1 FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.milestone_key = 'onboarding_6_products'
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
      ) AS six_products_completed,
      EXISTS (
        SELECT 1 FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.milestone_key = 'subscription_confirmed'
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
      ) AS subscription_confirmed,
      coalesce((
        SELECT sum(rr.coin_amount)
        FROM public.referral_rewards rr
        WHERE rr.referred_user_id = ra.referred_user_id
          AND rr.recipient_user_id = v_user_id
          AND rr.status = 'credited'
      ), 0) AS coins_earned
    FROM public.referral_attributions ra
    JOIN public.profiles p ON p.id = ra.referred_user_id
    LEFT JOIN public.sellers s ON s.owner_id = ra.referred_user_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    WHERE ra.referrer_user_id = v_user_id
    ORDER BY ra.created_at DESC
    LIMIT 50
  ) t;

  -- Enriched user reward history (strictly privacy-safe: only display names, rule name, and plain status copy)
  SELECT coalesce(jsonb_agg(row_to_json(r)), '[]'::jsonb)
  INTO v_reward_history
  FROM (
    SELECT
      rr.id,
      rr.milestone_key,
      rr.recipient_role,
      rr.coin_amount,
      rr.status,
      rr.wallet_transaction_id,
      rr.reversal_transaction_id,
      rr.reversal_reason,
      rr.created_at,
      rr.settled_at,
      rr.reversed_at,
      CASE
        WHEN rr.recipient_role = 'referred_user' THEN 'Your Account'
        ELSE coalesce(rsf.display_name, rp.display_name, 'Invited Member')
      END AS referred_display_name,
      coalesce(rl.name, initcap(replace(rr.milestone_key, '_', ' '))) AS rule_name,
      CASE
        WHEN rr.status = 'credited' THEN 'Credited directly into your unified Zitro Coin wallet'
        WHEN rr.status = 'under_review' THEN 'Held temporarily for standard verification'
        WHEN rr.status = 'pending' THEN 'Queued for automatic settlement'
        WHEN rr.status = 'reversed' THEN coalesce('Reversed: ' || rr.reversal_reason, 'Reward reversed after review')
        WHEN rr.status = 'rejected' THEN 'Not approved after verification review'
        ELSE 'Processing'
      END AS status_explanation
    FROM public.referral_rewards rr
    LEFT JOIN public.profiles rp ON rp.id = rr.referred_user_id
    LEFT JOIN public.sellers rs ON rs.owner_id = rr.referred_user_id
    LEFT JOIN public.storefronts rsf ON rsf.seller_id = rs.id
    LEFT JOIN public.referral_reward_rules rl ON rl.id = rr.rule_id
    WHERE rr.recipient_user_id = v_user_id
    ORDER BY rr.created_at DESC
    LIMIT 50
  ) r;

  SELECT * INTO v_my_attr FROM public.referral_attributions WHERE referred_user_id = v_user_id;
  IF v_my_attr.id IS NOT NULL THEN
    SELECT coalesce(sf.display_name, p.display_name, 'Zitro Market Member')
    INTO v_referrer_name
    FROM public.profiles p
    LEFT JOIN public.sellers s ON s.owner_id = p.id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    WHERE p.id = v_my_attr.referrer_user_id
    LIMIT 1;
  END IF;

  SELECT coalesce(jsonb_agg(row_to_json(m)), '[]'::jsonb)
  INTO v_my_milestones
  FROM (
    SELECT milestone_key, status, progress_count, threshold_count, completed_at
    FROM public.referral_milestones
    WHERE referred_user_id = v_user_id
    ORDER BY created_at ASC
  ) m;

  SELECT coalesce(max(product_threshold), 6) INTO v_product_threshold
  FROM public.referral_reward_rules
  WHERE milestone_key = 'onboarding_6_products';

  SELECT coalesce(pe.int_value, 6) INTO v_free_limit
  FROM public.plans p
  JOIN public.plan_entitlements pe ON pe.plan_id = p.id AND pe.key = 'max_active_listings'
  WHERE p.code = 'free' AND p.is_default = true
  LIMIT 1;

  SELECT coalesce(jsonb_agg(row_to_json(er)), '[]'::jsonb)
  INTO v_enabled_rules
  FROM (
    SELECT rule_key, name, milestone_key, recipient_role, reward_coins, product_threshold
    FROM public.referral_reward_rules
    WHERE is_enabled = true AND reward_coins > 0
    ORDER BY milestone_key, recipient_role
  ) er;

  RETURN jsonb_build_object(
    'identity', v_identity,
    'stats', jsonb_build_object(
      'total_visits', coalesce((v_identity->>'visit_count')::bigint, 0),
      'total_registered', v_total_registered,
      'profile_completed_count', v_profile_completed,
      'six_products_count', v_six_products,
      'subscribed_count', v_subscribed,
      'total_coins_earned', v_total_earned,
      'pending_rewards_coins', v_pending_coins,
      'credited_rewards_count', v_credited_count
    ),
    'referred_users', v_referred_users,
    'reward_history', v_reward_history,
    'my_onboarding', jsonb_build_object(
      'was_referred', (v_my_attr.id IS NOT NULL),
      'referrer_display_name', v_referrer_name,
      'referral_code_used', v_my_attr.referral_code_used,
      'attributed_at', v_my_attr.attributed_at,
      'has_display_name', v_has_display_name,
      'has_seller', (v_seller.id IS NOT NULL),
      'seller_mode', v_seller.mode,
      'profile_completed_ok', v_profile_completed_ok,
      'published_products_count', v_my_pub_products,
      'product_threshold', v_product_threshold,
      'free_plan_limit', v_free_limit,
      'milestones', v_my_milestones
    ),
    'enabled_rules', v_enabled_rules
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.get_my_referral_dashboard() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_referral_dashboard() TO authenticated, service_role;

-- Track migration cleanly
INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261115183000', 'phase_3_remediation_and_phase_4_social_engine')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
