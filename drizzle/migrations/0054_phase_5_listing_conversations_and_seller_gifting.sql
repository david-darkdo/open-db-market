-- ZITRO MARKET — PHASE 5
-- Dedicated Listing Conversations, Direct Seller Coin Gifting & Phase 4 Remediations
-- Sequential migration after 0053 (0052 and 0053 remain untouched).

-- ============================================================================
-- 1. Extend coin_gifts for Direct Seller Listing Gifting ('seller_listing')
-- ============================================================================
ALTER TABLE public.coin_gifts
  ALTER COLUMN comment_id DROP NOT NULL;

ALTER TABLE public.coin_gifts
  DROP CONSTRAINT IF EXISTS coin_gifts_gift_context_check;

ALTER TABLE public.coin_gifts
  ADD CONSTRAINT coin_gifts_gift_context_check
  CHECK (gift_context IN ('listing_comment', 'comment_reply', 'seller_listing'));

ALTER TABLE public.coin_gifts
  DROP CONSTRAINT IF EXISTS coin_gifts_context_comment_consistency;

ALTER TABLE public.coin_gifts
  ADD CONSTRAINT coin_gifts_context_comment_consistency
  CHECK (
    (gift_context = 'seller_listing' AND comment_id IS NULL)
    OR (gift_context IN ('listing_comment', 'comment_reply') AND comment_id IS NOT NULL)
  );

CREATE INDEX IF NOT EXISTS idx_coin_gifts_entity_context
  ON public.coin_gifts (entity_type, entity_id, gift_context, created_at DESC);

-- ============================================================================
-- 2. Dedicated Conversation Context RPC (anon + authenticated)
--    Resolves active listing/service, primary media, comment counts,
--    seller appreciation stats, and server-verified seller profile.
--    Strictly excludes private recipient wallet balances & owner_id.
-- ============================================================================
CREATE OR REPLACE FUNCTION public.get_listing_conversation_context(
  p_entity_type text,
  p_slug text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_viewer_id uuid := auth.uid();
  v_clean_slug text := nullif(btrim(coalesce(p_slug, '')), '');
  v_entity_id uuid;
  v_title text;
  v_slug text;
  v_amount numeric;
  v_currency_code text;
  v_price_unit text;
  v_is_starting_price boolean := false;
  v_city text;
  v_state text;
  v_primary_image_path text;
  v_seller_id uuid;
  v_seller_owner_id uuid;
  v_is_verified_seller boolean := false;
  v_store_name text;
  v_store_slug text;
  v_store_avatar_path text;
  v_comments_count integer := 0;
  v_top_level_count integer := 0;
  v_seller_gift_count integer := 0;
  v_seller_gift_coins_total bigint := 0;
BEGIN
  IF p_entity_type NOT IN ('product', 'service') OR v_clean_slug IS NULL THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  IF p_entity_type = 'product' THEN
    SELECT
      l.id,
      l.title,
      l.slug,
      coalesce(l.amount, l.price_ngn),
      coalesce(nullif(btrim(l.currency_code), ''), 'NGN'),
      l.price_unit,
      coalesce(l.is_starting_price, false),
      l.city,
      l.state,
      l.seller_id,
      s.owner_id,
      coalesce(s.is_verified, false),
      coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(p.display_name), ''), 'Zitro Seller'),
      sf.slug,
      av.storage_path,
      (
        SELECT ma.storage_path
        FROM public.listing_media lm
        JOIN public.media_assets ma ON ma.id = lm.media_id
        WHERE lm.listing_id = l.id
          AND ma.kind = 'image'
        ORDER BY (lm.role = 'primary') DESC, lm.position ASC
        LIMIT 1
      )
    INTO
      v_entity_id,
      v_title,
      v_slug,
      v_amount,
      v_currency_code,
      v_price_unit,
      v_is_starting_price,
      v_city,
      v_state,
      v_seller_id,
      v_seller_owner_id,
      v_is_verified_seller,
      v_store_name,
      v_store_slug,
      v_store_avatar_path,
      v_primary_image_path
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.profiles p ON p.id = s.owner_id
    LEFT JOIN public.media_assets av ON av.id = sf.avatar_media_id
    WHERE l.slug = v_clean_slug
      AND l.status = 'published'
      AND s.status = 'active'
    LIMIT 1;
  ELSE
    SELECT
      sv.id,
      sv.title,
      sv.slug,
      coalesce(sv.amount, sv.price),
      coalesce(nullif(btrim(sv.currency_code), ''), 'NGN'),
      sv.price_unit,
      coalesce(sv.is_starting_price, false),
      sv.city,
      sv.state,
      sv.seller_id,
      s.owner_id,
      coalesce(s.is_verified, false),
      coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(p.display_name), ''), 'Zitro Provider'),
      sf.slug,
      av.storage_path,
      (
        SELECT ma.storage_path
        FROM public.service_media sm
        JOIN public.media_assets ma ON ma.id = sm.media_id
        WHERE sm.service_id = sv.id
          AND ma.kind = 'image'
        ORDER BY sm.position ASC
        LIMIT 1
      )
    INTO
      v_entity_id,
      v_title,
      v_slug,
      v_amount,
      v_currency_code,
      v_price_unit,
      v_is_starting_price,
      v_city,
      v_state,
      v_seller_id,
      v_seller_owner_id,
      v_is_verified_seller,
      v_store_name,
      v_store_slug,
      v_store_avatar_path,
      v_primary_image_path
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.profiles p ON p.id = s.owner_id
    LEFT JOIN public.media_assets av ON av.id = sf.avatar_media_id
    WHERE sv.slug = v_clean_slug
      AND sv.status = 'published'
      AND s.status = 'active'
    LIMIT 1;
  END IF;

  IF v_entity_id IS NULL THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  SELECT count(*) INTO v_comments_count
  FROM public.listing_comments c
  WHERE c.entity_type = p_entity_type
    AND c.entity_id = v_entity_id
    AND c.status = 'published';

  SELECT count(*) INTO v_top_level_count
  FROM public.listing_comments c
  WHERE c.entity_type = p_entity_type
    AND c.entity_id = v_entity_id
    AND c.parent_comment_id IS NULL
    AND (c.status = 'published' OR c.replies_count > 0);

  SELECT
    count(*),
    coalesce(sum(cg.coin_amount), 0)
  INTO v_seller_gift_count, v_seller_gift_coins_total
  FROM public.coin_gifts cg
  WHERE cg.entity_type = p_entity_type
    AND cg.entity_id = v_entity_id
    AND cg.gift_context = 'seller_listing'
    AND cg.status = 'completed';

  RETURN jsonb_build_object(
    'found', true,
    'entity_type', p_entity_type,
    'entity_id', v_entity_id,
    'slug', v_slug,
    'title', v_title,
    'amount', v_amount,
    'currency_code', v_currency_code,
    'price_unit', v_price_unit,
    'is_starting_price', v_is_starting_price,
    'city', v_city,
    'state', v_state,
    'primary_image_path', v_primary_image_path,
    'listing_path', CASE
      WHEN p_entity_type = 'product' THEN '/p/' || v_slug
      ELSE '/service/' || v_slug
    END,
    'conversation_path', '/conversation/' || p_entity_type || '/' || v_slug,
    'seller', jsonb_build_object(
      'seller_id', v_seller_id,
      'display_name', v_store_name,
      'storefront_slug', v_store_slug,
      'avatar_path', v_store_avatar_path,
      'is_verified', v_is_verified_seller
    ),
    'is_viewer_seller', (v_viewer_id IS NOT NULL AND v_seller_owner_id = v_viewer_id),
    'can_gift_seller', (v_viewer_id IS NOT NULL AND v_seller_owner_id <> v_viewer_id),
    'comments_count', v_comments_count,
    'top_level_count', v_top_level_count,
    'seller_gift_count', v_seller_gift_count,
    'seller_gift_coins_total', v_seller_gift_coins_total
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.get_listing_conversation_context(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_listing_conversation_context(text, text) TO anon, authenticated, service_role;

-- ============================================================================
-- 3. Update create_listing_comment to deep-link into Dedicated Conversation Page
-- ============================================================================
CREATE OR REPLACE FUNCTION public.create_listing_comment(
  p_entity_type text,
  p_entity_id uuid,
  p_body text,
  p_parent_comment_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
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
  ELSE
    SELECT sv.seller_id, s.owner_id, sv.title, sv.slug
    INTO v_comment.seller_id, v_seller_owner_id, v_listing_title, v_listing_slug
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    WHERE sv.id = p_entity_id AND sv.status = 'published' AND s.status = 'active';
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

  v_action_url := '/conversation/' || p_entity_type || '/' || coalesce(v_listing_slug, '') || '?comment=' || v_comment.id::text;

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
          'entity_type', p_entity_type,
          'entity_id', p_entity_id,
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
          'entity_type', p_entity_type,
          'entity_id', p_entity_id,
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
          'entity_type', p_entity_type,
          'entity_id', p_entity_id,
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
    'conversation_path', v_action_url,
    'created_at', v_comment.created_at
  );
END;
$function$;

-- ============================================================================
-- 4. Update send_comment_coin_gift:
--    - Enforce strict IDEMPOTENCY_MISMATCH payload validation (comment_id & amount)
--    - Update notification action_url to Dedicated Conversation Page (?comment=)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.send_comment_coin_gift(
  p_comment_id uuid,
  p_coin_amount bigint,
  p_idempotency_key text,
  p_note text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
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
    IF v_existing.gift_context NOT IN ('listing_comment', 'comment_reply')
       OR v_existing.comment_id IS DISTINCT FROM p_comment_id
       OR v_existing.coin_amount <> p_coin_amount THEN
      RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Request key was already used with a different target or coin amount';
    END IF;
    SELECT balance - reserved_balance INTO v_spendable FROM public.wallets WHERE user_id = v_sender_id;
    RETURN jsonb_build_object(
      'success', true,
      'idempotent', true,
      'gift_id', v_existing.id,
      'gift_context', v_existing.gift_context,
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
  ELSE
    SELECT sv.title, sv.slug INTO v_listing_title, v_listing_slug
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    WHERE sv.id = v_comment.entity_id AND sv.status = 'published' AND s.status = 'active';
  END IF;

  IF v_listing_slug IS NULL THEN
    RAISE EXCEPTION 'LISTING_UNAVAILABLE: Target listing is no longer published';
  END IF;

  v_action_url := '/conversation/' || v_comment.entity_type || '/' || v_listing_slug || '?comment=' || v_comment.id::text;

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
    IF v_existing.gift_context NOT IN ('listing_comment', 'comment_reply')
       OR v_existing.comment_id IS DISTINCT FROM p_comment_id
       OR v_existing.coin_amount <> p_coin_amount THEN
      RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Request key was already used with a different target or coin amount';
    END IF;
    RETURN jsonb_build_object(
      'success', true,
      'idempotent', true,
      'gift_id', v_existing.id,
      'gift_context', v_existing.gift_context,
      'comment_id', v_existing.comment_id,
      'coin_amount', v_existing.coin_amount,
      'sender_transaction_id', v_existing.sender_transaction_id,
      'sender_spendable_balance', v_spendable
    );
  END IF;

  -- 1. Post Sender Debit Transaction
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

  -- 2. Post Recipient Credit Transaction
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

  -- 6. Privacy-safe real-time gift notification to recipient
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
      'gift_context', v_gift.gift_context,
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
    'gift_context', v_gift.gift_context,
    'comment_id', v_gift.comment_id,
    'coin_amount', v_gift.coin_amount,
    'sender_transaction_id', v_gift.sender_transaction_id,
    'sender_spendable_balance', (v_spendable - p_coin_amount)
  );
END;
$function$;

-- ============================================================================
-- 5. New Direct Seller Listing Gift RPC: send_seller_coin_gift
--    Server resolves recipient strict from listings/services -> sellers.owner_id.
--    Uses unified wallets + double-entry coin_ledger_entries + escrow_reserve.
-- ============================================================================
CREATE OR REPLACE FUNCTION public.send_seller_coin_gift(
  p_entity_type text,
  p_entity_id uuid,
  p_coin_amount bigint,
  p_idempotency_key text,
  p_note text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sender_id uuid := auth.uid();
  v_clean_key text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  v_clean_note text := nullif(left(regexp_replace(btrim(coalesce(p_note, '')), '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g'), 200), '');
  v_existing public.coin_gifts;
  v_seller_id uuid;
  v_recipient_id uuid;
  v_listing_title text;
  v_listing_slug text;
  v_store_name text;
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
  v_action_url text;
  v_daily_count int := 0;
BEGIN
  IF v_sender_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Sign in to send Zitro Coins';
  END IF;

  IF p_entity_type NOT IN ('product', 'service') OR p_entity_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_ENTITY: Target must be a valid published listing or service';
  END IF;

  IF v_clean_key IS NULL OR char_length(v_clean_key) < 8 THEN
    RAISE EXCEPTION 'INVALID_IDEMPOTENCY_KEY: Valid request key required';
  END IF;

  IF p_coin_amount IS NULL OR p_coin_amount < 1 OR p_coin_amount > 50000 THEN
    RAISE EXCEPTION 'INVALID_GIFT_AMOUNT: Gift amount must be between 1 and 50,000 Zitro Coins';
  END IF;

  -- Fast idempotency check before acquiring wallet locks
  SELECT * INTO v_existing FROM public.coin_gifts WHERE idempotency_key = v_clean_key;
  IF v_existing.id IS NOT NULL THEN
    IF v_existing.sender_user_id <> v_sender_id THEN
      RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: Request key belongs to another transaction';
    END IF;
    IF v_existing.gift_context <> 'seller_listing'
       OR v_existing.entity_type <> p_entity_type
       OR v_existing.entity_id <> p_entity_id
       OR v_existing.coin_amount <> p_coin_amount THEN
      RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Request key was already used with a different target or coin amount';
    END IF;
    SELECT balance - reserved_balance INTO v_spendable FROM public.wallets WHERE user_id = v_sender_id;
    RETURN jsonb_build_object(
      'success', true,
      'idempotent', true,
      'gift_id', v_existing.id,
      'gift_context', v_existing.gift_context,
      'entity_type', v_existing.entity_type,
      'entity_id', v_existing.entity_id,
      'coin_amount', v_existing.coin_amount,
      'sender_transaction_id', v_existing.sender_transaction_id,
      'sender_spendable_balance', coalesce(v_spendable, 0)
    );
  END IF;

  -- Strictly resolve seller owner server-side (never accept recipient ID from client)
  IF p_entity_type = 'product' THEN
    SELECT l.seller_id, s.owner_id, l.title, l.slug, nullif(btrim(sf.display_name), '')
    INTO v_seller_id, v_recipient_id, v_listing_title, v_listing_slug, v_store_name
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    WHERE l.id = p_entity_id AND l.status = 'published' AND s.status = 'active';
  ELSE
    SELECT sv.seller_id, s.owner_id, sv.title, sv.slug, nullif(btrim(sf.display_name), '')
    INTO v_seller_id, v_recipient_id, v_listing_title, v_listing_slug, v_store_name
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    WHERE sv.id = p_entity_id AND sv.status = 'published' AND s.status = 'active';
  END IF;

  IF v_recipient_id IS NULL OR v_listing_slug IS NULL THEN
    RAISE EXCEPTION 'LISTING_UNAVAILABLE: Target listing or seller is not active';
  END IF;

  IF v_recipient_id = v_sender_id THEN
    RAISE EXCEPTION 'SELF_GIFT_FORBIDDEN: You cannot send a coin gift to yourself';
  END IF;

  v_action_url := '/conversation/' || p_entity_type || '/' || v_listing_slug;

  -- Daily gift frequency guard against scripted wallet drain/abuse
  SELECT count(*) INTO v_daily_count
  FROM public.coin_gifts
  WHERE sender_user_id = v_sender_id
    AND created_at > now() - interval '24 hours';
  IF v_daily_count >= 100 THEN
    RAISE EXCEPTION 'GIFT_RATE_LIMIT: Daily gifting limit reached';
  END IF;

  -- Ensure both wallets exist and lock in deterministic UUID order (prevents deadlocks)
  INSERT INTO public.wallets (user_id) VALUES (v_sender_id) ON CONFLICT (user_id) DO NOTHING;
  INSERT INTO public.wallets (user_id) VALUES (v_recipient_id) ON CONFLICT (user_id) DO NOTHING;

  IF v_sender_id < v_recipient_id THEN
    v_first_id := v_sender_id;
    v_second_id := v_recipient_id;
  ELSE
    v_first_id := v_recipient_id;
    v_second_id := v_sender_id;
  END IF;

  PERFORM 1 FROM public.wallets WHERE user_id = v_first_id FOR UPDATE;
  PERFORM 1 FROM public.wallets WHERE user_id = v_second_id FOR UPDATE;

  SELECT * INTO v_sender_wallet FROM public.wallets WHERE user_id = v_sender_id;
  SELECT * INTO v_recipient_wallet FROM public.wallets WHERE user_id = v_recipient_id;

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

  SELECT coalesce(v_store_name, nullif(btrim(p.display_name), ''), 'Zitro Seller')
  INTO v_recipient_name
  FROM public.profiles p
  WHERE p.id = v_recipient_id
  LIMIT 1;

  -- Re-check idempotency inside lock window
  SELECT * INTO v_existing FROM public.coin_gifts WHERE idempotency_key = v_clean_key;
  IF v_existing.id IS NOT NULL THEN
    IF v_existing.gift_context <> 'seller_listing'
       OR v_existing.entity_type <> p_entity_type
       OR v_existing.entity_id <> p_entity_id
       OR v_existing.coin_amount <> p_coin_amount THEN
      RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Request key was already used with a different target or coin amount';
    END IF;
    RETURN jsonb_build_object(
      'success', true,
      'idempotent', true,
      'gift_id', v_existing.id,
      'gift_context', v_existing.gift_context,
      'entity_type', v_existing.entity_type,
      'entity_id', v_existing.entity_id,
      'coin_amount', v_existing.coin_amount,
      'sender_transaction_id', v_existing.sender_transaction_id,
      'sender_spendable_balance', v_spendable
    );
  END IF;

  -- 1. Post Sender Debit Transaction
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
    'Seller Gift to ' || coalesce(v_recipient_name, 'Zitro Seller'),
    jsonb_build_object(
      'gift_context', 'seller_listing',
      'entity_type', p_entity_type,
      'entity_id', p_entity_id,
      'listing_title', v_listing_title,
      'listing_slug', v_listing_slug,
      'seller_id', v_seller_id,
      'recipient_user_id', v_recipient_id,
      'recipient_display_name', v_recipient_name,
      'note', v_clean_note
    )
  ) RETURNING * INTO v_tx_sent;

  -- Ledger pair 1: Debit sender user_wallet, Credit escrow_reserve
  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_tx_sent.id, 'user_wallet', v_sender_wallet.id, v_sender_id, 'debit', p_coin_amount),
    (v_tx_sent.id, 'escrow_reserve', NULL, NULL, 'credit', p_coin_amount);

  -- 2. Post Recipient Credit Transaction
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
    v_recipient_id,
    v_recipient_id,
    p_coin_amount,
    'completed',
    v_clean_key || ':received',
    'Seller Gift from ' || coalesce(v_sender_name, 'Zitro Member'),
    jsonb_build_object(
      'gift_context', 'seller_listing',
      'entity_type', p_entity_type,
      'entity_id', p_entity_id,
      'listing_title', v_listing_title,
      'listing_slug', v_listing_slug,
      'seller_id', v_seller_id,
      'sender_user_id', v_sender_id,
      'sender_display_name', v_sender_name,
      'note', v_clean_note
    )
  ) RETURNING * INTO v_tx_received;

  -- Ledger pair 2: Debit escrow_reserve, Credit recipient user_wallet
  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_tx_received.id, 'escrow_reserve', NULL, NULL, 'debit', p_coin_amount),
    (v_tx_received.id, 'user_wallet', v_recipient_wallet.id, v_recipient_id, 'credit', p_coin_amount);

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
    'seller_listing',
    p_entity_type,
    p_entity_id,
    NULL,
    v_sender_id,
    v_recipient_id,
    p_coin_amount,
    v_clean_note,
    v_tx_sent.id,
    v_tx_received.id,
    v_clean_key,
    'completed'
  ) RETURNING * INTO v_gift;

  -- 5. Privacy-safe real-time notification to seller (never exposes balance figures)
  PERFORM public.emit_user_notification(
    v_recipient_id,
    'coin_gift_received',
    'gifts',
    v_sender_name || ' gifted your shop ' || p_coin_amount::text || ' Zitro Coins',
    coalesce('"' || v_clean_note || '" — on ' || left(v_listing_title, 48), 'Appreciation gift on your listing: ' || left(v_listing_title, 48)),
    v_sender_id,
    'seller_gift',
    v_gift.id,
    p_entity_type,
    p_entity_id,
    NULL,
    v_action_url,
    false,
    jsonb_build_object(
      'gift_context', 'seller_listing',
      'coin_amount', p_coin_amount,
      'sender_name', v_sender_name,
      'listing_title', v_listing_title,
      'listing_slug', v_listing_slug,
      'seller_id', v_seller_id
    ),
    'notif_seller_gift_' || v_gift.id::text
  );

  RETURN jsonb_build_object(
    'success', true,
    'idempotent', false,
    'gift_id', v_gift.id,
    'gift_context', v_gift.gift_context,
    'entity_type', v_gift.entity_type,
    'entity_id', v_gift.entity_id,
    'coin_amount', v_gift.coin_amount,
    'sender_transaction_id', v_gift.sender_transaction_id,
    'sender_spendable_balance', (v_spendable - p_coin_amount)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.send_seller_coin_gift(text, uuid, bigint, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_seller_coin_gift(text, uuid, bigint, text, text) TO authenticated, service_role;

-- ============================================================================
-- 6. Update admin_reverse_coin_gift to safely handle comment_id IS NULL (seller_listing)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.admin_reverse_coin_gift(p_gift_id uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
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
    jsonb_build_object('gift_id', v_gift.id, 'gift_context', v_gift.gift_context, 'reason', v_clean_reason)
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
    jsonb_build_object('gift_id', v_gift.id, 'gift_context', v_gift.gift_context, 'reason', v_clean_reason)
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

  IF v_gift.comment_id IS NOT NULL THEN
    UPDATE public.listing_comments
    SET gift_coins_total = greatest(0, gift_coins_total - v_gift.coin_amount),
        gift_count = greatest(0, gift_count - 1),
        updated_at = now()
    WHERE id = v_gift.comment_id;
  END IF;

  INSERT INTO public.social_moderation_audit_logs (
    actor_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_admin_id, v_gift.sender_user_id),
    'coin_gift_reversed',
    'coin_gift',
    v_gift.id,
    to_jsonb(v_gift),
    jsonb_build_object('status', 'reversed', 'gift_context', v_gift.gift_context, 'debit_tx', v_rev_debit_tx.id, 'credit_tx', v_rev_credit_tx.id),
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
    jsonb_build_object('coin_amount', v_gift.coin_amount, 'gift_context', v_gift.gift_context),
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
    jsonb_build_object('coin_amount', v_gift.coin_amount, 'gift_context', v_gift.gift_context),
    'notif_gift_rev_snd_' || v_gift.id::text
  );

  RETURN jsonb_build_object(
    'success', true,
    'gift_id', v_gift.id,
    'gift_context', v_gift.gift_context,
    'reversal_tx_id', v_rev_debit_tx.id,
    'refund_tx_id', v_rev_credit_tx.id
  );
END;
$function$;

-- ============================================================================
-- 7. Update admin_get_social_moderation_overview to expose Seller vs Comment Gift breakdown
--    and Dedicated Conversation deep-links
-- ============================================================================
CREATE OR REPLACE FUNCTION public.admin_get_social_moderation_overview(
  p_search text DEFAULT NULL::text,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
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
    'seller_gifts_count', (SELECT count(*) FROM public.coin_gifts WHERE status = 'completed' AND gift_context = 'seller_listing'),
    'seller_gifts_coins', (SELECT coalesce(sum(coin_amount), 0) FROM public.coin_gifts WHERE status = 'completed' AND gift_context = 'seller_listing'),
    'comment_gifts_count', (SELECT count(*) FROM public.coin_gifts WHERE status = 'completed' AND gift_context IN ('listing_comment', 'comment_reply')),
    'comment_gifts_coins', (SELECT coalesce(sum(coin_amount), 0) FROM public.coin_gifts WHERE status = 'completed' AND gift_context IN ('listing_comment', 'comment_reply')),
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
      coalesce('/conversation/' || c.entity_type || '/' || coalesce(l.slug, sv.slug) || '?comment=' || c.id::text, '/activity') AS listing_path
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
      coalesce('/conversation/' || c.entity_type || '/' || coalesce(l.slug, sv.slug) || '?comment=' || c.id::text, '/activity') AS listing_path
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
      coalesce(
        '/conversation/' || g.entity_type || '/' || coalesce(l.slug, sv.slug) ||
        CASE WHEN g.comment_id IS NOT NULL THEN '?comment=' || g.comment_id::text ELSE '' END,
        '/activity'
      ) AS conversation_path,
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
       OR coalesce(l.title, sv.title, '') ILIKE '%' || v_search || '%'
       OR coalesce(g.note, '') ILIKE '%' || v_search || '%'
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
$function$;

-- Track migration cleanly
INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261115230000', 'phase_5_listing_conversations_and_seller_gifting')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
