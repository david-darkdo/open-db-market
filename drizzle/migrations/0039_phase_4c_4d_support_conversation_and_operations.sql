-- ============================================================================
-- ZITRO MARKET — PHASE 4C–4D MIGRATION (0039)
-- EXPERIENCE REFINEMENT, BUYER CONFIDENCE & MARKETPLACE TRUST
-- ============================================================================

-- 1. Support Cases Schema Enhancements (Callback Completion, WhatsApp Escalation, In-Progress Status)
ALTER TABLE public.support_cases
  ADD COLUMN IF NOT EXISTS callback_completed_at timestamptz,
  ADD COLUMN IF NOT EXISTS callback_completed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS whatsapp_escalated_at timestamptz;

DO $$
DECLARE
  v_con record;
BEGIN
  FOR v_con IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.support_cases'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) ILIKE '%status%'
  LOOP
    EXECUTE format('ALTER TABLE public.support_cases DROP CONSTRAINT IF EXISTS %I', v_con.conname);
  END LOOP;
END $$;

ALTER TABLE public.support_cases
  ADD CONSTRAINT support_cases_status_check
  CHECK (status IN ('new', 'open', 'in_progress', 'awaiting_customer', 'awaiting_support', 'escalated', 'resolved', 'closed'));

-- 1b. Fix create_support_case so anonymous visitors (auth.uid() IS NULL) never dereference an unassigned v_profile record
DROP FUNCTION IF EXISTS public.create_support_case(text, text, text, text, text, text, text);

CREATE OR REPLACE FUNCTION public.create_support_case(
  p_initial_message text,
  p_category text DEFAULT 'general',
  p_subject text DEFAULT NULL,
  p_contact_name text DEFAULT NULL,
  p_contact_email text DEFAULT NULL,
  p_contact_phone text DEFAULT NULL,
  p_session_id text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_seller_id uuid;
  v_role text := 'visitor';
  v_clean_msg text := btrim(coalesce(p_initial_message, ''));
  v_clean_subject text := btrim(coalesce(p_subject, ''));
  v_clean_cat text := lower(btrim(coalesce(p_category, 'general')));
  v_ref text;
  v_case_id uuid;
  v_profile_name text := NULL;
  v_profile_email text := NULL;
  v_name text;
  v_email text;
  v_phone text;
  v_support_wa text;
BEGIN
  IF char_length(v_clean_msg) < 3 OR char_length(v_clean_msg) > 5000 THEN
    RAISE EXCEPTION 'INVALID_SUPPORT_MESSAGE: Message must be between 3 and 5000 characters.';
  END IF;

  IF v_clean_cat NOT IN ('general', 'buying', 'selling', 'subscriptions', 'verification', 'account', 'technical', 'report', 'other') THEN
    v_clean_cat := 'general';
  END IF;

  IF v_user_id IS NOT NULL THEN
    v_role := 'buyer';
    SELECT p.display_name, u.email
    INTO v_profile_name, v_profile_email
    FROM auth.users u
    LEFT JOIN public.profiles p ON p.id = u.id
    WHERE u.id = v_user_id;

    SELECT s.id,
           CASE WHEN s.mode = 'service' THEN 'service_provider' ELSE 'seller' END,
           s.whatsapp_e164
    INTO v_seller_id, v_role, v_phone
    FROM public.sellers s
    WHERE s.owner_id = v_user_id
    LIMIT 1;
  END IF;

  v_name := coalesce(nullif(btrim(p_contact_name), ''), v_profile_name);
  v_email := coalesce(nullif(btrim(p_contact_email), ''), v_profile_email);
  v_phone := coalesce(nullif(btrim(p_contact_phone), ''), v_phone);

  IF v_clean_subject = '' THEN
    v_clean_subject := left(v_clean_msg, 80);
  END IF;

  v_ref := 'ZM-' || to_char(clock_timestamp(), 'YYMM') || '-' || upper(substr(md5(gen_random_uuid()::text), 1, 5));

  INSERT INTO public.support_cases (
    reference_code,
    user_id,
    seller_id,
    session_id,
    requester_role,
    contact_name,
    contact_email,
    contact_phone,
    category,
    subject,
    initial_message,
    status,
    preferred_contact_method
  ) VALUES (
    v_ref,
    v_user_id,
    v_seller_id,
    nullif(btrim(coalesce(p_session_id, '')), ''),
    v_role,
    v_name,
    v_email,
    v_phone,
    v_clean_cat,
    v_clean_subject,
    v_clean_msg,
    'new',
    'in_app'
  )
  RETURNING id INTO v_case_id;

  INSERT INTO public.support_case_messages (
    case_id,
    sender_user_id,
    sender_type,
    is_internal_note,
    body
  ) VALUES (
    v_case_id,
    v_user_id,
    'customer',
    false,
    v_clean_msg
  );

  SELECT trim(both '"' from (value::text)) INTO v_support_wa
  FROM public.app_settings
  WHERE key = 'support_whatsapp_e164';

  RETURN jsonb_build_object(
    'id', v_case_id,
    'reference_code', v_ref,
    'status', 'new',
    'category', v_clean_cat,
    'subject', v_clean_subject,
    'support_whatsapp_e164', v_support_wa
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.create_support_case(text, text, text, text, text, text, text) TO anon, authenticated, service_role;

-- 2. Secure Support Conversation Retrieval RPC (Authenticated Owner, Session Owner, or Admin)
CREATE OR REPLACE FUNCTION public.get_support_case_conversation(
  p_case_id uuid,
  p_session_id text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_is_admin boolean := public.is_admin();
  v_clean_session text := btrim(coalesce(p_session_id, ''));
  v_case record;
  v_messages jsonb;
  v_support_wa text;
BEGIN
  SELECT * INTO v_case
  FROM public.support_cases
  WHERE id = p_case_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'CASE_NOT_FOUND';
  END IF;

  IF NOT (
    v_is_admin
    OR (v_user_id IS NOT NULL AND v_case.user_id = v_user_id)
    OR (v_case.user_id IS NULL AND v_case.session_id IS NOT NULL AND v_clean_session <> '' AND v_case.session_id = v_clean_session)
  ) THEN
    RAISE EXCEPTION 'NOT_AUTHORIZED';
  END IF;

  SELECT coalesce(jsonb_agg(m ORDER BY m.created_at ASC), '[]'::jsonb)
  INTO v_messages
  FROM (
    SELECT
      id,
      case_id,
      sender_type,
      CASE WHEN v_is_admin THEN is_internal_note ELSE false END AS is_internal_note,
      body,
      created_at
    FROM public.support_case_messages
    WHERE case_id = p_case_id
      AND (v_is_admin OR is_internal_note = false)
    ORDER BY created_at ASC
    LIMIT 200
  ) m;

  SELECT trim(both '"' from (value::text)) INTO v_support_wa
  FROM public.app_settings
  WHERE key = 'support_whatsapp_e164';

  RETURN jsonb_build_object(
    'case', jsonb_build_object(
      'id', v_case.id,
      'reference_code', v_case.reference_code,
      'category', v_case.category,
      'subject', v_case.subject,
      'initial_message', v_case.initial_message,
      'status', v_case.status,
      'preferred_contact_method', v_case.preferred_contact_method,
      'callback_requested', v_case.callback_requested,
      'callback_phone', v_case.callback_phone,
      'callback_context', v_case.callback_context,
      'callback_completed_at', v_case.callback_completed_at,
      'whatsapp_escalated_at', v_case.whatsapp_escalated_at,
      'contact_name', v_case.contact_name,
      'contact_phone', v_case.contact_phone,
      'created_at', v_case.created_at,
      'updated_at', v_case.updated_at,
      'resolved_at', v_case.resolved_at
    ),
    'messages', v_messages,
    'support_whatsapp_e164', v_support_wa
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_support_case_conversation(uuid, text) TO anon, authenticated, service_role;

-- 3. Secure Customer Support Cases List RPC (Authenticated Owner or Session Owner)
CREATE OR REPLACE FUNCTION public.list_customer_support_cases(
  p_session_id text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_clean_session text := btrim(coalesce(p_session_id, ''));
  v_rows jsonb;
BEGIN
  IF v_user_id IS NULL AND v_clean_session = '' THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT coalesce(jsonb_agg(r ORDER BY r.updated_at DESC), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      c.id,
      c.reference_code,
      c.category,
      c.subject,
      c.initial_message,
      c.status,
      c.preferred_contact_method,
      c.callback_requested,
      c.callback_completed_at,
      c.whatsapp_escalated_at,
      c.created_at,
      c.updated_at,
      EXISTS (
        SELECT 1 FROM public.support_case_messages m
        WHERE m.case_id = c.id
          AND m.sender_type = 'support_agent'
          AND m.is_internal_note = false
      ) AS has_support_reply,
      (
        SELECT m.body FROM public.support_case_messages m
        WHERE m.case_id = c.id AND m.is_internal_note = false
        ORDER BY m.created_at DESC
        LIMIT 1
      ) AS last_message_body
    FROM public.support_cases c
    WHERE (
      (v_user_id IS NOT NULL AND c.user_id = v_user_id)
      OR (v_user_id IS NULL AND c.user_id IS NULL AND c.session_id IS NOT NULL AND v_clean_session <> '' AND c.session_id = v_clean_session)
    )
    ORDER BY c.updated_at DESC
    LIMIT 20
  ) r;

  RETURN v_rows;
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_customer_support_cases(text) TO anon, authenticated, service_role;

-- 4. Upgrade add_support_case_message to support both Authenticated & Session Owners + Reopening Resolved Cases
DROP FUNCTION IF EXISTS public.add_support_case_message(uuid, text, boolean);

CREATE OR REPLACE FUNCTION public.add_support_case_message(
  p_case_id uuid,
  p_body text,
  p_is_internal_note boolean DEFAULT false,
  p_session_id text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_is_admin boolean := public.is_admin();
  v_clean_session text := btrim(coalesce(p_session_id, ''));
  v_case record;
  v_clean_body text := btrim(coalesce(p_body, ''));
  v_msg_id uuid;
  v_sender_type text;
  v_internal boolean := false;
BEGIN
  IF char_length(v_clean_body) < 1 OR char_length(v_clean_body) > 5000 THEN
    RAISE EXCEPTION 'INVALID_MESSAGE_LENGTH';
  END IF;

  SELECT * INTO v_case
  FROM public.support_cases
  WHERE id = p_case_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'CASE_NOT_FOUND';
  END IF;

  IF v_is_admin THEN
    v_sender_type := 'support_agent';
    v_internal := coalesce(p_is_internal_note, false);
  ELSIF (v_user_id IS NOT NULL AND v_case.user_id = v_user_id)
     OR (v_case.user_id IS NULL AND v_case.session_id IS NOT NULL AND v_clean_session <> '' AND v_case.session_id = v_clean_session) THEN
    IF v_case.status = 'closed' THEN
      RAISE EXCEPTION 'CASE_CLOSED: This support conversation is closed. Please start a new conversation.';
    END IF;
    v_sender_type := 'customer';
    v_internal := false;
  ELSE
    RAISE EXCEPTION 'NOT_AUTHORIZED';
  END IF;

  INSERT INTO public.support_case_messages (
    case_id,
    sender_user_id,
    sender_type,
    is_internal_note,
    body
  ) VALUES (
    p_case_id,
    v_user_id,
    v_sender_type,
    v_internal,
    v_clean_body
  )
  RETURNING id INTO v_msg_id;

  IF NOT v_internal THEN
    UPDATE public.support_cases
    SET updated_at = clock_timestamp(),
        status = CASE
          WHEN v_is_admin AND status IN ('new', 'open', 'in_progress', 'awaiting_support') THEN 'awaiting_customer'
          WHEN NOT v_is_admin AND status IN ('awaiting_customer', 'resolved') THEN 'awaiting_support'
          ELSE status
        END,
        resolved_at = CASE
          WHEN NOT v_is_admin AND status = 'resolved' THEN NULL
          ELSE resolved_at
        END
    WHERE id = p_case_id;
  ELSE
    UPDATE public.support_cases
    SET updated_at = clock_timestamp()
    WHERE id = p_case_id;
  END IF;

  RETURN jsonb_build_object(
    'id', v_msg_id,
    'case_id', p_case_id,
    'sender_type', v_sender_type,
    'is_internal_note', v_internal
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.add_support_case_message(uuid, text, boolean, text) TO anon, authenticated, service_role;

-- 5. Upgrade update_support_case_preference (Idempotent Callback Protection & WhatsApp Escalation Timestamp)
CREATE OR REPLACE FUNCTION public.update_support_case_preference(
  p_case_id uuid,
  p_method text,
  p_session_id text DEFAULT '',
  p_callback_phone text DEFAULT NULL,
  p_callback_name text DEFAULT NULL,
  p_callback_context text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_case record;
  v_phone text;
  v_name text;
  v_ctx text;
  v_support_wa text;
BEGIN
  IF p_method IS NULL OR p_method NOT IN ('whatsapp', 'callback', 'in_app') THEN
    RAISE EXCEPTION 'INVALID_CONTACT_METHOD';
  END IF;

  SELECT * INTO v_case
  FROM public.support_cases
  WHERE id = p_case_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'CASE_NOT_FOUND';
  END IF;

  IF NOT (
    public.is_admin()
    OR (v_user_id IS NOT NULL AND v_case.user_id = v_user_id)
    OR (v_case.user_id IS NULL AND v_case.session_id IS NOT NULL AND v_case.session_id = btrim(coalesce(p_session_id, '')))
  ) THEN
    RAISE EXCEPTION 'NOT_AUTHORIZED';
  END IF;

  IF p_method = 'callback' THEN
    v_phone := coalesce(nullif(btrim(p_callback_phone), ''), v_case.callback_phone, v_case.contact_phone);
    IF coalesce(v_phone, '') = '' OR char_length(regexp_replace(v_phone, '[^0-9]', '', 'g')) < 7 THEN
      RAISE EXCEPTION 'CALLBACK_PHONE_REQUIRED: Please provide a valid phone number so our team can call you.';
    END IF;
    v_name := coalesce(nullif(btrim(p_callback_name), ''), v_case.contact_name);
    v_ctx := nullif(btrim(p_callback_context), '');

    -- Prevent duplicate accidental callback submissions if already requested with the same phone
    IF v_case.callback_requested = true AND v_case.callback_phone = v_phone AND v_case.callback_completed_at IS NULL THEN
      RETURN jsonb_build_object(
        'ok', true,
        'id', v_case.id,
        'reference_code', v_case.reference_code,
        'preferred_contact_method', 'callback',
        'callback_requested', true,
        'callback_phone', v_phone,
        'deduplicated', true
      );
    END IF;

    UPDATE public.support_cases
    SET preferred_contact_method = 'callback',
        callback_requested = true,
        callback_completed_at = NULL,
        callback_completed_by = NULL,
        callback_phone = v_phone,
        contact_phone = coalesce(contact_phone, v_phone),
        contact_name = coalesce(v_name, contact_name),
        callback_context = coalesce(v_ctx, callback_context),
        status = CASE WHEN status IN ('new', 'open') THEN 'awaiting_support' ELSE status END,
        updated_at = clock_timestamp()
    WHERE id = p_case_id;

    INSERT INTO public.support_case_messages (
      case_id,
      sender_user_id,
      sender_type,
      is_internal_note,
      body
    ) VALUES (
      p_case_id,
      v_user_id,
      'system',
      false,
      'Customer requested a phone callback at ' || v_phone ||
      CASE WHEN v_ctx IS NOT NULL THEN ' — Note: ' || v_ctx ELSE '' END
    );

    RETURN jsonb_build_object(
      'ok', true,
      'id', v_case.id,
      'reference_code', v_case.reference_code,
      'preferred_contact_method', 'callback',
      'callback_requested', true,
      'callback_phone', v_phone
    );
  ELSIF p_method = 'whatsapp' THEN
    UPDATE public.support_cases
    SET preferred_contact_method = 'whatsapp',
        whatsapp_escalated_at = coalesce(whatsapp_escalated_at, clock_timestamp()),
        status = CASE WHEN status = 'new' THEN 'awaiting_support' ELSE status END,
        updated_at = clock_timestamp()
    WHERE id = p_case_id;

    IF v_case.whatsapp_escalated_at IS NULL THEN
      INSERT INTO public.support_case_messages (
        case_id,
        sender_user_id,
        sender_type,
        is_internal_note,
        body
      ) VALUES (
        p_case_id,
        v_user_id,
        'system',
        false,
        'Customer selected Continue on WhatsApp for support reference ' || v_case.reference_code || '.'
      );
    END IF;

    SELECT trim(both '"' from (value::text)) INTO v_support_wa
    FROM public.app_settings
    WHERE key = 'support_whatsapp_e164';

    RETURN jsonb_build_object(
      'ok', true,
      'id', v_case.id,
      'reference_code', v_case.reference_code,
      'preferred_contact_method', 'whatsapp',
      'support_whatsapp_e164', v_support_wa
    );
  END IF;

  RETURN jsonb_build_object('ok', true, 'id', v_case.id, 'reference_code', v_case.reference_code);
END;
$$;

GRANT EXECUTE ON FUNCTION public.update_support_case_preference(uuid, text, text, text, text, text) TO anon, authenticated, service_role;

-- 6. Upgrade admin_update_support_case (Support in_progress & Record Callback Completion)
DROP FUNCTION IF EXISTS public.admin_update_support_case(uuid, text, uuid, text);

CREATE OR REPLACE FUNCTION public.admin_update_support_case(
  p_case_id uuid,
  p_status text DEFAULT NULL,
  p_assigned_admin_id uuid DEFAULT NULL,
  p_internal_note text DEFAULT NULL,
  p_mark_callback_completed boolean DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_case record;
  v_new_status text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  SELECT * INTO v_case
  FROM public.support_cases
  WHERE id = p_case_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'CASE_NOT_FOUND';
  END IF;

  v_new_status := coalesce(nullif(btrim(p_status), ''), v_case.status);
  IF v_new_status NOT IN ('new', 'open', 'in_progress', 'awaiting_customer', 'awaiting_support', 'escalated', 'resolved', 'closed') THEN
    RAISE EXCEPTION 'INVALID_CASE_STATUS';
  END IF;

  UPDATE public.support_cases
  SET status = v_new_status,
      assigned_admin_id = COALESCE(p_assigned_admin_id, assigned_admin_id),
      callback_completed_at = CASE
        WHEN p_mark_callback_completed IS TRUE THEN clock_timestamp()
        WHEN p_mark_callback_completed IS FALSE THEN NULL
        ELSE callback_completed_at
      END,
      callback_completed_by = CASE
        WHEN p_mark_callback_completed IS TRUE THEN auth.uid()
        WHEN p_mark_callback_completed IS FALSE THEN NULL
        ELSE callback_completed_by
      END,
      resolved_at = CASE
        WHEN v_new_status = 'resolved' AND resolved_at IS NULL THEN clock_timestamp()
        WHEN v_new_status IN ('new', 'open', 'in_progress', 'awaiting_customer', 'awaiting_support', 'escalated') THEN NULL
        ELSE resolved_at
      END,
      updated_at = clock_timestamp()
  WHERE id = p_case_id;

  IF p_mark_callback_completed IS TRUE AND v_case.callback_completed_at IS NULL THEN
    INSERT INTO public.support_case_messages (
      case_id,
      sender_user_id,
      sender_type,
      is_internal_note,
      body
    ) VALUES (
      p_case_id,
      auth.uid(),
      'system',
      false,
      'Zitro Market Support marked the requested phone callback as completed.'
    );
  END IF;

  IF btrim(coalesce(p_internal_note, '')) <> '' THEN
    INSERT INTO public.support_case_messages (
      case_id,
      sender_user_id,
      sender_type,
      is_internal_note,
      body
    ) VALUES (
      p_case_id,
      auth.uid(),
      'support_agent',
      true,
      btrim(p_internal_note)
    );
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'id', p_case_id,
    'status', v_new_status,
    'callback_completed_at', CASE WHEN p_mark_callback_completed IS TRUE THEN clock_timestamp() ELSE v_case.callback_completed_at END
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.admin_update_support_case(uuid, text, uuid, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_support_case(uuid, text, uuid, text, boolean) TO authenticated, service_role;

-- 7. Normalize FAQ Categories & Seed Additional Recommended FAQs & Guides (Workstream C)
UPDATE public.support_faqs SET category = 'Buying & Orders' WHERE category = 'Buying';
UPDATE public.support_faqs SET category = 'Selling & Showrooms' WHERE category = 'Selling';
UPDATE public.support_faqs SET category = 'Subscriptions & Payments' WHERE category = 'Subscriptions';
UPDATE public.support_faqs SET category = 'Account & Security' WHERE category = 'Accounts & Profiles';
UPDATE public.support_faqs SET category = 'Platform Policies' WHERE category = 'Privacy & Safety';

INSERT INTO public.support_faqs (category, question, answer, sort_order, is_published)
SELECT v.category, v.question, v.answer, v.sort_order, true
FROM (
  VALUES
    ('Buying & Orders', 'How do I confirm product availability?', 'Click "Enquire on WhatsApp" on the product page or check out your seller-grouped cart on WhatsApp to message the showroom directly and confirm live stock, specifications, and delivery arrangements before paying.', 25),
    ('Buying & Orders', 'How do I know whether a seller is verified?', 'Approved businesses display the official "Verified Business" badge on their showroom header and product or service cards. Verification means Zitro Market administrators have reviewed the seller''s submitted business evidence.', 35),
    ('Buying & Orders', 'What should I do if a seller does not respond?', 'If a seller does not respond on WhatsApp within a reasonable time, you can browse alternative showrooms in the same category or location using Zitro Market Search, or start a support conversation if you need assistance.', 55),
    ('Selling & Showrooms', 'How can customers discover my showroom?', 'Customers discover your showroom through Zitro Market keyword and dimension search, category and subcategory browsing, the interactive location map, and external search engines via Zitro Market''s automated XML sitemaps.', 25),
    ('Selling & Showrooms', 'How do I track showroom visitors?', 'Open your public showroom while signed into your seller account and click the private "Visitors" button on your showroom header. You can switch between Current Month and Previous Month visitor counts and daily breakdowns.', 45),
    ('Selling & Showrooms', 'How do I see product clicks and inquiries?', 'On your showroom, each product card displays a compact owner-only click badge in the top-right corner. Clicking it opens a Product Performance summary showing Clicks, Detail Views, and WhatsApp Inquiries. Full analytics are also available in Seller Centre under Business Performance.', 55),
    ('Subscriptions & Payments', 'How do I submit a payment receipt?', 'On the Subscriptions page, select a plan matching your seller mode, transfer the monthly fee to one of the displayed official Zitro Market receiving bank accounts, and upload your transfer screenshot for administrator verification.', 25),
    ('Verification & Trust', 'How long does verification take?', 'Verification requests are reviewed by Zitro Market administrators in the Verification Queue. You can check the live status of your request (Pending review, Changes requested, Approved, or Rejected) inside Seller Centre.', 25),
    ('Verification & Trust', 'Can I change my business details after verification?', 'Yes, you can update your showroom description, photos, and contact details from your profile editor. Keep your business identity accurate so your verified status remains in good standing.', 45),
    ('Account & Security', 'What should I do if I cannot sign in?', 'Use the password reset option on the Sign In page to receive a secure recovery link at your registered email address, or start a support conversation and select "Account & Login" for assistance.', 35),
    ('Platform Policies', 'What products and services are prohibited?', 'Counterfeit goods, stolen property, illegal substances, weapons, fraudulent financial schemes, and misleading or deceptive listings are strictly prohibited on Zitro Market.', 15),
    ('Platform Policies', 'What happens when a listing violates marketplace rules?', 'Zitro Market administrators may unpublish, reject, or remove non-compliant listings and suspend seller accounts that violate marketplace rules. All moderation actions are recorded in the platform audit log.', 25)
) AS v(category, question, answer, sort_order)
WHERE NOT EXISTS (
  SELECT 1 FROM public.support_faqs f WHERE lower(f.question) = lower(v.question)
);

-- Seed additional recommended Marketplace Guides & Policies (Section 5.2)
INSERT INTO public.support_guides (slug, category, heading, short_description, body_content, sort_order, is_published)
SELECT v.slug, v.category, v.heading, v.short_description, v.body_content, v.sort_order, true
FROM (
  VALUES
    (
      'business-verification-guide',
      'Trust & Policies',
      'Business Verification Guide',
      'How business verification works on Zitro Market, what evidence is reviewed, and what the Verified badge represents.',
      E'Business verification helps buyers identify established merchants and service providers on Zitro Market.\n\n1. Submitting a Request: Sign in to Seller Centre and open the Verification tab. Provide your business structure (such as CAC registration, trade association membership, or workshop identity), registration number if applicable, and verification notes.\n2. Administrative Review: Zitro Market administrators review your submission and showroom completeness. Decisions are logged in an immutable verification history.\n3. Verification Statuses:\n   • Not Submitted: No verification application has been sent yet.\n   • Pending Review: Your application is in the administrator review queue.\n   • Changes Requested: Additional details or clarification were requested by the review team.\n   • Approved: Your showroom and listings display the official Verified Business badge.\n   • Rejected: The submission did not meet verification requirements.\n4. What the Badge Means: The Verified Business badge confirms that Zitro Market reviewed the seller''s submitted business information. It is not a financial guarantee or escrow warranty; buyers should always follow standard commercial diligence.',
      65
    ),
    (
      'reporting-a-problem-on-zitro-market',
      'Trust & Policies',
      'Reporting a Problem',
      'How to report misleading listings, unresponsive sellers, technical issues, or suspicious marketplace activity.',
      E'If you encounter a problem on Zitro Market, our support and moderation team is ready to assist:\n\n1. Start a Support Conversation: Click "Start a Support Conversation" at the top of the Customer Support Centre.\n2. Select "Reporting a Problem": Choose the Reporting a Problem topic chip or type a description of the issue, including the showroom name, product title, or relevant details.\n3. Choose How to Continue: Once your support case reference (ZM-YYMM-XXXXX) is created, you can continue in the conversation thread, escalate directly to Zitro Market Support on WhatsApp, or request a phone callback.\n4. Administrative Investigation: Our team reviews reported listings and sellers through the Command Center and takes appropriate moderation action.',
      75
    ),
    (
      'marketplace-terms-and-conditions',
      'Trust & Policies',
      'Marketplace Terms and Conditions',
      'Official platform rules governing buying, selling, subscriptions, content accuracy, and commercial conduct on Zitro Market.',
      E'Welcome to Zitro Market. By accessing or using Zitro Market, you agree to these Marketplace Terms and Conditions:\n\n1. Role of Zitro Market: Zitro Market is an online commercial discovery venue connecting buyers with independent product merchants and service providers. Zitro Market is not a party to buyer-seller transactions, does not hold funds in escrow, and does not process buyer-to-seller payments.\n2. Seller Obligations: Merchants and service providers must provide accurate business identities, genuine product or service photographs, truthful specifications, and valid WhatsApp contact numbers.\n3. Subscription Plans: Active publication in public feeds and search requires an active subscription plan matching the seller''s mode (Product Merchant or Service Provider). Plan limits are enforced automatically.\n4. Prohibited Conduct: Fraudulent representation, price manipulation, counterfeit goods, and abusive conduct are strictly prohibited and may result in immediate listing removal or account suspension.',
      85
    ),
    (
      'zitro-market-privacy-policy',
      'Trust & Policies',
      'Privacy Policy',
      'How Zitro Market collects, uses, and protects buyer, seller, and support data across the platform.',
      E'Zitro Market respects your privacy and protects personal and business information with strict access controls:\n\n1. Account & Business Information: We collect account email addresses and public showroom information that sellers choose to publish (business name, description, location, and public WhatsApp contact).\n2. Anonymous Browsing & Analytics Privacy: When buyers browse products, services, or showrooms, Zitro Market records aggregate engagement events using anonymous session identifiers. Sellers never see visitor names, phone numbers, email addresses, or personal identities.\n3. Support & Verification Records: Support conversations, callback phone numbers, and business verification submissions are protected by database row-level security and are accessible only to the submitting user and authorized Zitro Market administrators.\n4. Data Security: Private seller analytics, internal moderation notes, and subscription receipts are isolated by strict server-side ownership checks.',
      90
    )
) AS v(slug, category, heading, short_description, body_content, sort_order)
WHERE NOT EXISTS (
  SELECT 1 FROM public.support_guides g WHERE g.slug = v.slug
);

-- 8. Upgrade get_command_center_telemetry with Pending Payments, Expired Subscriptions & Support Escalation Counts
CREATE OR REPLACE FUNCTION public.get_command_center_telemetry(p_days integer DEFAULT 30)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_days integer := greatest(1, least(coalesce(p_days, 30), 90));
  v_payload jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  WITH search_metrics AS (
    SELECT
      count(*) AS total_searches,
      count(*) FILTER (WHERE results_count = 0) AS zero_result_searches,
      round(
        CASE WHEN count(*) > 0
          THEN (count(*) FILTER (WHERE results_count = 0)::numeric / count(*)::numeric) * 100.0
          ELSE 0.0
        END, 1
      ) AS zero_result_rate_pct,
      round(coalesce(avg(duration_ms), 0)::numeric, 1) AS avg_duration_ms,
      round(coalesce(avg(results_count), 0)::numeric, 1) AS avg_results_count,
      count(DISTINCT query_normalized) AS unique_queries
    FROM public.search_events
    WHERE created_at > clock_timestamp() - (v_days || ' days')::interval
  ),
  event_metrics AS (
    SELECT
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'product') AS product_views,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click') AND entity_type = 'product') AS product_card_clicks,
      count(*) FILTER (WHERE event_type = 'search_click' AND entity_type = 'product') AS product_search_clicks,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'service') AS service_views,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click') AND entity_type = 'service') AS service_card_clicks,
      count(*) FILTER (WHERE event_type = 'search_click' AND entity_type = 'service') AS service_search_clicks,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom') AS showroom_views,
      count(DISTINCT session_id) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom') AS showroom_unique_sessions,
      count(*) FILTER (WHERE event_type = 'search_click') AS search_clicks,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click')) AS card_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry') AS whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'cart') AS cart_inquiries,
      count(*) AS total_events
    FROM public.marketplace_events
    WHERE created_at > clock_timestamp() - (v_days || ' days')::interval
  ),
  top_searches AS (
    SELECT coalesce(jsonb_agg(sub), '[]'::jsonb) AS top_searches
    FROM (
      SELECT
        query_raw,
        query_normalized,
        count(*) AS query_count,
        round(avg(results_count)::numeric, 1) AS avg_results
      FROM public.search_events
      WHERE created_at > clock_timestamp() - (v_days || ' days')::interval
      GROUP BY query_raw, query_normalized
      ORDER BY query_count DESC
      LIMIT 10
    ) sub
  ),
  zero_searches AS (
    SELECT coalesce(jsonb_agg(sub), '[]'::jsonb) AS zero_searches
    FROM (
      SELECT
        query_raw,
        query_normalized,
        count(*) AS query_count,
        max(created_at) AS last_seen
      FROM public.search_events
      WHERE results_count = 0
        AND created_at > clock_timestamp() - (v_days || ' days')::interval
      GROUP BY query_raw, query_normalized
      ORDER BY query_count DESC
      LIMIT 10
    ) sub
  ),
  daily_search_series AS (
    SELECT coalesce(jsonb_agg(d ORDER BY d.day), '[]'::jsonb) AS trend
    FROM (
      SELECT
        dt::date AS day,
        count(se.id) AS searches,
        count(se.id) FILTER (WHERE se.results_count = 0) AS zero_results
      FROM generate_series(
        (current_date - (least(v_days, 30) - 1)),
        current_date,
        interval '1 day'
      ) dt
      LEFT JOIN public.search_events se ON se.created_at::date = dt::date
      GROUP BY dt::date
    ) d
  ),
  outbox_metrics AS (
    SELECT coalesce(jsonb_object_agg(status, count), '{}'::jsonb) AS outbox_by_status
    FROM (
      SELECT status, count(*) AS count
      FROM public.seo_discovery_outbox
      GROUP BY status
    ) s
  ),
  sub_by_plan AS (
    SELECT coalesce(jsonb_agg(sp), '[]'::jsonb) AS rows
    FROM (
      SELECT
        p.code AS plan_code,
        p.name AS plan_name,
        p.target_mode::text AS target_mode,
        count(ss.id) AS active_count
      FROM public.plans p
      LEFT JOIN public.seller_subscriptions ss
        ON ss.plan_id = p.id
        AND ss.status = 'active'
        AND ss.expires_at > now()
      WHERE p.is_active = true
      GROUP BY p.id, p.code, p.name, p.target_mode, p.sort_order
      ORDER BY p.target_mode, p.sort_order
    ) sp
  )
  SELECT
    jsonb_build_object(
      'time_window_days', v_days,
      'overview', jsonb_build_object(
        'total_listings', (SELECT count(*) FROM public.listings),
        'published_listings', (SELECT count(*) FROM public.listings WHERE status = 'published'),
        'draft_listings', (SELECT count(*) FROM public.listings WHERE status = 'draft'),
        'total_services', (SELECT count(*) FROM public.services),
        'published_services', (SELECT count(*) FROM public.services WHERE status = 'published'),
        'draft_services', (SELECT count(*) FROM public.services WHERE status = 'draft'),
        'total_storefronts', (SELECT count(*) FROM public.storefronts),
        'active_storefronts', (
          SELECT count(*) FROM public.storefronts st
          JOIN public.sellers s ON s.id = st.seller_id
          WHERE s.status = 'active'
        ),
        'total_sellers', (SELECT count(*) FROM public.sellers),
        'active_sellers', (SELECT count(*) FROM public.sellers WHERE status = 'active'),
        'product_sellers', (SELECT count(*) FROM public.sellers WHERE mode = 'product'),
        'service_providers', (SELECT count(*) FROM public.sellers WHERE mode = 'service'),
        'verified_sellers', (SELECT count(*) FROM public.sellers WHERE is_verified = true),
        'catalogue_families', (SELECT count(*) FROM public.catalogue_families WHERE is_active = true)
      ),
      'search', (SELECT to_jsonb(search_metrics.*) FROM search_metrics),
      'top_queries', (SELECT top_searches FROM top_searches),
      'zero_result_queries', (SELECT zero_searches FROM zero_searches),
      'daily_search_trend', (SELECT trend FROM daily_search_series),
      'events', (SELECT to_jsonb(event_metrics.*) FROM event_metrics),
      'seo_outbox', (SELECT outbox_by_status FROM outbox_metrics),
      'commercial_operations', jsonb_build_object(
        'active_subscriptions', (
          SELECT count(*) FROM public.seller_subscriptions
          WHERE status = 'active' AND expires_at > now()
        ),
        'expiring_soon_subscriptions', (
          SELECT count(*) FROM public.seller_subscriptions
          WHERE status = 'active'
            AND expires_at > now()
            AND expires_at <= now() + interval '14 days'
        ),
        'expired_subscriptions', (
          SELECT count(*) FROM public.seller_subscriptions
          WHERE status = 'expired' OR (status = 'active' AND expires_at <= now())
        ),
        'pending_payment_submissions', (
          SELECT count(*) FROM public.payment_submissions
          WHERE status IN ('awaiting_approval', 'processing', 'pending')
        ),
        'active_product_subscriptions', (
          SELECT count(*) FROM public.seller_subscriptions ss
          JOIN public.plans p ON p.id = ss.plan_id
          WHERE ss.status = 'active' AND ss.expires_at > now() AND p.target_mode = 'product'
        ),
        'active_service_subscriptions', (
          SELECT count(*) FROM public.seller_subscriptions ss
          JOIN public.plans p ON p.id = ss.plan_id
          WHERE ss.status = 'active' AND ss.expires_at > now() AND p.target_mode = 'service'
        ),
        'subscriptions_by_plan', (SELECT rows FROM sub_by_plan),
        'pending_verifications', (
          SELECT count(*) FROM public.verification_requests WHERE workflow_state = 'pending'
        ),
        'approved_verifications', (
          SELECT count(*) FROM public.verification_requests WHERE workflow_state = 'approved'
        ),
        'rejected_verifications', (
          SELECT count(*) FROM public.verification_requests WHERE workflow_state = 'rejected'
        ),
        'open_support_cases', (
          SELECT count(*) FROM public.support_cases WHERE status NOT IN ('resolved', 'closed')
        ),
        'new_support_cases', (
          SELECT count(*) FROM public.support_cases WHERE status = 'new'
        ),
        'in_progress_support_cases', (
          SELECT count(*) FROM public.support_cases WHERE status IN ('open', 'in_progress', 'awaiting_support')
        ),
        'callback_support_cases', (
          SELECT count(*) FROM public.support_cases
          WHERE callback_requested = true AND callback_completed_at IS NULL AND status NOT IN ('resolved', 'closed')
        ),
        'completed_callbacks', (
          SELECT count(*) FROM public.support_cases
          WHERE callback_requested = true AND callback_completed_at IS NOT NULL
        ),
        'whatsapp_escalated_cases', (
          SELECT count(*) FROM public.support_cases
          WHERE whatsapp_escalated_at IS NOT NULL OR preferred_contact_method = 'whatsapp'
        ),
        'resolved_support_cases', (
          SELECT count(*) FROM public.support_cases WHERE status IN ('resolved', 'closed')
        ),
        'published_faqs', (
          SELECT count(*) FROM public.support_faqs WHERE is_published = true
        ),
        'published_guides', (
          SELECT count(*) FROM public.support_guides WHERE is_published = true
        )
      )
    ) INTO v_payload;

  RETURN v_payload;
END;
$$;

-- 9. Upgrade get_seller_analytics with Partial-Month Flag, Full Previous-Month Summary & Active Subscription Entitlements
CREATE OR REPLACE FUNCTION public.get_seller_analytics(
  p_seller_id uuid,
  p_days integer DEFAULT 30,
  p_period text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_days integer := greatest(1, least(coalesce(p_days, 30), 90));
  v_period_key text := coalesce(nullif(btrim(p_period), ''), 'rolling_days');
  v_start_ts timestamptz;
  v_end_ts timestamptz;
  v_prev_month_start timestamptz := date_trunc('month', clock_timestamp() - interval '1 month');
  v_prev_month_end timestamptz := date_trunc('month', clock_timestamp());
  v_period_label text;
  v_seller record;
  v_store record;
  v_prev_visits bigint := 0;
  v_prev_unique_sessions bigint := 0;
  v_prev_summary jsonb;
  v_sub_info jsonb;
  v_payload jsonb;
BEGIN
  IF auth.uid() IS NULL OR (NOT public.is_admin() AND NOT public.owns_seller(p_seller_id)) THEN
    RAISE EXCEPTION 'NOT_AUTHORIZED';
  END IF;

  SELECT id, mode, status, is_verified, owner_id, created_at INTO v_seller
  FROM public.sellers
  WHERE id = p_seller_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'SELLER_NOT_FOUND';
  END IF;

  SELECT display_name, slug, created_at INTO v_store
  FROM public.storefronts
  WHERE seller_id = p_seller_id;

  IF v_period_key = 'current_month' THEN
    v_start_ts := date_trunc('month', clock_timestamp());
    v_end_ts := clock_timestamp();
    v_period_label := to_char(v_start_ts, 'FMMonth YYYY');
  ELSIF v_period_key = 'previous_month' THEN
    v_start_ts := v_prev_month_start;
    v_end_ts := v_prev_month_end;
    v_period_label := to_char(v_start_ts, 'FMMonth YYYY');
  ELSE
    v_period_key := 'rolling_days';
    v_start_ts := clock_timestamp() - (v_days || ' days')::interval;
    v_end_ts := clock_timestamp();
    v_period_label := 'Last ' || v_days || ' days';
  END IF;

  -- Previous full calendar month summary for transparent comparison
  SELECT
    count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom'),
    count(DISTINCT session_id) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom'),
    jsonb_build_object(
      'period_label', to_char(v_prev_month_start, 'FMMonth YYYY'),
      'period_start', to_char(v_prev_month_start::date, 'YYYY-MM-DD'),
      'period_end', to_char((v_prev_month_end - interval '1 day')::date, 'YYYY-MM-DD'),
      'showroom_views', count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom'),
      'showroom_unique_sessions', count(DISTINCT session_id) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom'),
      'product_card_clicks', count(*) FILTER (WHERE event_type IN ('card_click', 'search_click') AND entity_type = 'product'),
      'product_views', count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'product'),
      'service_card_clicks', count(*) FILTER (WHERE event_type IN ('card_click', 'search_click') AND entity_type = 'service'),
      'service_views', count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'service'),
      'total_card_clicks', count(*) FILTER (WHERE event_type IN ('card_click', 'search_click')),
      'total_views', count(*) FILTER (WHERE event_type = 'view'),
      'total_whatsapp_inquiries', count(*) FILTER (WHERE event_type = 'whatsapp_inquiry'),
      'cart_inquiries', count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'cart')
    )
  INTO v_prev_visits, v_prev_unique_sessions, v_prev_summary
  FROM public.marketplace_events
  WHERE seller_id = p_seller_id
    AND created_at >= v_prev_month_start
    AND created_at < v_prev_month_end;

  -- Active subscription & plan entitlements context
  SELECT jsonb_build_object(
    'plan_id', p.id,
    'plan_code', p.code,
    'plan_name', p.name,
    'target_mode', p.target_mode,
    'status', ss.status,
    'starts_at', ss.starts_at,
    'expires_at', ss.expires_at,
    'entitlements', coalesce(
      (
        SELECT jsonb_object_agg(pe.key, pe.int_value)
        FROM public.plan_entitlements pe
        WHERE pe.plan_id = p.id
      ),
      '{}'::jsonb
    )
  )
  INTO v_sub_info
  FROM public.seller_subscriptions ss
  JOIN public.plans p ON p.id = ss.plan_id
  WHERE ss.seller_id = p_seller_id
    AND ss.status = 'active'
    AND ss.expires_at > now()
  ORDER BY ss.expires_at DESC
  LIMIT 1;

  WITH seller_events AS (
    SELECT *
    FROM public.marketplace_events
    WHERE seller_id = p_seller_id
      AND created_at >= v_start_ts
      AND created_at <= v_end_ts
  ),
  overall_metrics AS (
    SELECT
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'product') AS product_views,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click') AND entity_type = 'product') AS product_card_clicks,
      count(*) FILTER (WHERE event_type = 'search_click' AND entity_type = 'product') AS product_search_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'product') AS product_whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'service') AS service_views,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click') AND entity_type = 'service') AS service_card_clicks,
      count(*) FILTER (WHERE event_type = 'search_click' AND entity_type = 'service') AS service_search_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'service') AS service_whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom') AS showroom_views,
      count(DISTINCT session_id) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom') AS showroom_unique_sessions,
      v_prev_visits AS prev_month_showroom_views,
      v_prev_unique_sessions AS prev_month_unique_sessions,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'showroom') AS showroom_whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'cart') AS cart_inquiries,
      count(*) FILTER (WHERE event_type = 'view') AS total_views,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click')) AS total_card_clicks,
      count(*) FILTER (WHERE event_type = 'search_click') AS total_search_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry') AS total_whatsapp_inquiries,
      count(*) AS total_engagement_events
    FROM seller_events
  ),
  per_product_map AS (
    SELECT coalesce(
      jsonb_object_agg(
        p_row.id::text,
        jsonb_build_object(
          'views', p_row.views,
          'card_clicks', p_row.card_clicks,
          'search_clicks', p_row.search_clicks,
          'whatsapp_inquiries', p_row.whatsapp_inquiries
        )
      ),
      '{}'::jsonb
    ) AS map_json
    FROM (
      SELECT
        l.id,
        count(e.id) FILTER (WHERE e.event_type = 'view') AS views,
        count(e.id) FILTER (WHERE e.event_type IN ('card_click', 'search_click')) AS card_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS whatsapp_inquiries
      FROM public.listings l
      LEFT JOIN seller_events e ON e.entity_id = l.id AND e.entity_type = 'product'
      WHERE l.seller_id = p_seller_id
      GROUP BY l.id
    ) p_row
  ),
  top_products AS (
    SELECT coalesce(jsonb_agg(p), '[]'::jsonb) AS listings
    FROM (
      SELECT
        l.id,
        l.title,
        l.slug,
        l.status,
        count(e.id) FILTER (WHERE e.event_type = 'view') AS views,
        count(e.id) FILTER (WHERE e.event_type IN ('card_click', 'search_click')) AS card_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS whatsapp_inquiries
      FROM public.listings l
      LEFT JOIN seller_events e ON e.entity_id = l.id AND e.entity_type = 'product'
      WHERE l.seller_id = p_seller_id AND l.status = 'published'
      GROUP BY l.id, l.title, l.slug, l.status
      ORDER BY whatsapp_inquiries DESC, card_clicks DESC, views DESC
      LIMIT 15
    ) p
  ),
  top_services AS (
    SELECT coalesce(jsonb_agg(s), '[]'::jsonb) AS services
    FROM (
      SELECT
        sv.id,
        sv.title,
        sv.slug,
        sv.status,
        count(e.id) FILTER (WHERE e.event_type = 'view') AS views,
        count(e.id) FILTER (WHERE e.event_type IN ('card_click', 'search_click')) AS card_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS whatsapp_inquiries
      FROM public.services sv
      LEFT JOIN seller_events e ON e.entity_id = sv.id AND e.entity_type = 'service'
      WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
      GROUP BY sv.id, sv.title, sv.slug, sv.status
      ORDER BY whatsapp_inquiries DESC, card_clicks DESC, views DESC
      LIMIT 15
    ) s
  ),
  daily_trend AS (
    SELECT coalesce(jsonb_agg(d ORDER BY d.day), '[]'::jsonb) AS trend
    FROM (
      SELECT
        dt::date AS day,
        count(e.id) FILTER (WHERE e.event_type = 'view' AND e.entity_type = 'showroom') AS showroom_visits,
        count(e.id) FILTER (WHERE e.event_type = 'view') AS views,
        count(e.id) FILTER (WHERE e.event_type IN ('card_click', 'search_click')) AS card_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS inquiries
      FROM generate_series(
        v_start_ts::date,
        least(current_date, v_end_ts::date),
        interval '1 day'
      ) dt
      LEFT JOIN seller_events e ON e.created_at::date = dt::date
      GROUP BY dt::date
    ) d
  )
  SELECT
    jsonb_build_object(
      'seller_id', p_seller_id,
      'store_name', v_store.display_name,
      'store_slug', v_store.slug,
      'store_created_at', v_store.created_at,
      'mode', v_seller.mode,
      'status', v_seller.status,
      'is_verified', v_seller.is_verified,
      'time_window_days', v_days,
      'period_mode', v_period_key,
      'period_key', v_period_key,
      'period_label', v_period_label,
      'is_partial_period', (v_period_key = 'current_month'),
      'period_start', to_char(v_start_ts::date, 'YYYY-MM-DD'),
      'period_end', to_char(least(current_date, v_end_ts::date), 'YYYY-MM-DD'),
      'metrics', (SELECT to_jsonb(overall_metrics.*) FROM overall_metrics),
      'previous_month_summary', v_prev_summary,
      'subscription', v_sub_info,
      'product_metrics_by_id', (SELECT map_json FROM per_product_map),
      'top_products', (SELECT listings FROM top_products),
      'top_services', (SELECT services FROM top_services),
      'daily_trend', (SELECT trend FROM daily_trend)
    ) INTO v_payload;

  RETURN v_payload;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.get_command_center_telemetry(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_command_center_telemetry(integer) TO authenticated, service_role;

REVOKE EXECUTE ON FUNCTION public.get_seller_analytics(uuid, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_seller_analytics(uuid, integer, text) TO authenticated, service_role;
