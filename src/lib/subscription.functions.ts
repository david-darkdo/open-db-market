import { createServerFn } from '@tanstack/react-start';
import { z } from 'zod';
import { requireSupabaseAuth } from '@/integrations/supabase/auth-middleware';

async function db(): Promise<any> {
  const { publicDb } = await import('./public-db.server');
  return publicDb();
}

/**
 * Returns current seller subscription state, active plan, entitlements,
 * and any pending/processing submission (with 2-minute auto-activation).
 */
export const getSellerSubscriptionStateFn = createServerFn({ method: 'GET' })
  .middleware([requireSupabaseAuth])
  .validator((input: { sellerId?: string } | undefined) => input)
  .handler(async ({ context, data }) => {
    const supabase = context.supabase;
    const userId = context.userId;

    // 1. Resolve seller belonging to the authenticated user
    const { data: seller, error: sellerError } = await (supabase as any)
      .from('sellers')
      .select('id, owner_id, mode, status, plan_id, storefronts(country_code, state, city)')
      .eq('owner_id', userId)
      .maybeSingle();

    if (sellerError) {
      console.error('[subscription] seller lookup error', sellerError);
      throw new Error(`SELLER_LOOKUP_FAILED: ${sellerError.message}`);
    }

    if (!seller) {
      return {
        authenticated: true,
        seller: null,
        activeSubscription: null,
        activePlanId: null,
        activePlan: null,
        processingSubmission: null,
      };
    }

    // Security check: do not allow a user to retrieve another seller's subscription state
    if (data?.sellerId && data.sellerId !== seller.id) {
      const { data: adminCheck } = await (supabase as any).rpc('is_admin');
      if (!adminCheck) {
        throw new Error('UNAUTHORIZED_SELLER_ACCESS');
      }
    }

    // Activate any due submissions for this seller immediately
    try {
      await (supabase as any).rpc('check_and_activate_due_submissions', { p_seller_id: seller.id });
    } catch (checkErr) {
      console.warn('[subscription] check_and_activate_due_submissions error', checkErr);
    }

    // Fetch active subscription
    const nowIso = new Date().toISOString();
    const { data: activeSubs, error: activeSubsError } = await (supabase as any)
      .from('seller_subscriptions')
      .select('id, seller_id, plan_id, status, starts_at, expires_at, plans(*, plan_entitlements(*))')
      .eq('seller_id', seller.id)
      .eq('status', 'active')
      .lte('starts_at', nowIso)
      .or(`expires_at.is.null,expires_at.gt.${nowIso}`)
      .order('expires_at', { ascending: false, nullsFirst: false })
      .limit(1);

    if (activeSubsError) throw new Error(`ACTIVE_SUBSCRIPTION_LOOKUP_FAILED: ${activeSubsError.message}`);
    const activeSubscription = activeSubs?.[0] ?? null;
    const relatedPlan = (activeSubscription as any)?.plans;
    let activePlan = Array.isArray(relatedPlan) ? relatedPlan[0] ?? null : relatedPlan ?? null;

    // Do not depend on Supabase's nested relationship serialization for the
    // plan icon/name. Resolve the plan directly from the active subscription's
    // plan_id when the relationship payload is absent.
    const activePlanId = activeSubscription?.plan_id ?? null;
    if (activePlanId && !activePlan) {
      const { data: resolvedPlan, error: resolvedPlanError } = await (supabase as any)
        .from('plans')
        .select('*, plan_entitlements(*)')
        .eq('id', activePlanId)
        .maybeSingle();
      if (resolvedPlanError) throw resolvedPlanError;
      activePlan = resolvedPlan;
    }

    // Target mode isolation: ensure active plan matches seller mode
    if (activePlan?.target_mode && activePlan.target_mode !== seller.mode) {
      activePlan = null;
    }

    // Legacy sellers may have a paid plan_id but no subscription-history rows.
    // Support that state without reviving an expired subscription: if any
    // subscription history exists, the active-subscription query above remains
    // authoritative and an expired plan is not presented as active.
    if (!activeSubscription && seller.plan_id) {
      const { count, error: historyError } = await (supabase as any)
        .from('seller_subscriptions')
        .select('id', { count: 'exact', head: true })
        .eq('seller_id', seller.id);
      if (historyError) throw historyError;
      if ((count ?? 0) === 0) {
        const { data: legacyPlan, error: legacyPlanError } = await (supabase as any)
          .from('plans')
          .select('*, plan_entitlements(*)')
          .eq('id', seller.plan_id)
          .eq('is_default', false)
          .maybeSingle();
        if (legacyPlanError) throw legacyPlanError;
        if (legacyPlan && Number(legacyPlan.amount_monthly) > 0 && (!legacyPlan.target_mode || legacyPlan.target_mode === seller.mode)) {
          activePlan = legacyPlan;
        }
      }
    }

    // Fetch processing, pending, or awaiting_approval submission
    const { data: subs } = await (supabase as any)
      .from('payment_submissions')
      .select('id, reference, amount, currency_code, status, processing_started_at, auto_activate_at, processing_completed_at, proof_media_id, plans(name, code, target_mode), receiving_bank_accounts(*)')
      .eq('seller_id', seller.id)
      .in('status', ['processing', 'pending', 'awaiting_approval'])
      .order('created_at', { ascending: false })
      .limit(1);

    const processingSubmission = subs?.[0] ?? null;

    return {
      authenticated: true,
      seller,
      activeSubscription,
      activePlanId: activeSubscription?.plan_id ?? (activePlan ? activePlan.id : null),
      activePlan,
      processingSubmission,
    };
  });

/**
 * Returns available plans for the seller's mode and country.
 */
export const getAvailablePlansFn = createServerFn({ method: 'GET' })
  .validator((input: { mode: 'product' | 'service'; countryCode?: string | null }) => input)
  .handler(async ({ data: input }) => {
    const sb = await db();
    let query = sb
      .from('plans')
      .select('*, plan_entitlements(*)')
      .eq('is_active', true)
      .eq('target_mode', input.mode)
      .order('sort_order', { ascending: true });

    if (input.countryCode) {
      query = query.or(`country_code.is.null,country_code.eq.${input.countryCode}`);
    } else {
      query = query.is('country_code', null);
    }

    const { data, error } = await query;
    if (error) throw error;
    return data ?? [];
  });

/**
 * Returns active receiving bank accounts configured by administrator.
 */
export const getReceivingAccountsFn = createServerFn({ method: 'GET' })
  .validator((input: { currencyCode?: string; countryCode?: string } | undefined) => input)
  .handler(async ({ data: input }) => {
    const sb = await db();
    let query = sb
      .from('receiving_bank_accounts')
      .select('*')
      .eq('is_active', true)
      .order('sort_order', { ascending: true });

    if (input?.currencyCode) {
      query = query.eq('currency_code', input.currencyCode);
    }
    if (input?.countryCode) {
      query = query.or(`country_code.is.null,country_code.eq.${input.countryCode}`);
    }

    const { data, error } = await query;
    if (error) throw error;
    return data ?? [];
  });

/**
 * Creates a payment submission when a seller transfers and uploads receipt screenshot.
 * Defaults to 2-minute auto-activation delay.
 */
export const createPaymentSubmissionFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .validator(
    z.object({
      planId: z.string().uuid(),
      accountId: z.string().uuid().optional().nullable(),
      proofMediaId: z.string().uuid().optional().nullable(),
      delayMinutes: z.number().min(0.5).max(60).default(2),
      coinReservationId: z.string().uuid().optional().nullable(),
    })
  )
  .handler(async ({ context, data: input }) => {
    const supabase = context.supabase;
    const userId = context.userId;

    // Confirm seller
    const { data: seller, error: sErr } = await (supabase as any)
      .from('sellers')
      .select('id, mode, status')
      .eq('owner_id', userId)
      .maybeSingle();

    if (sErr || !seller || seller.status !== 'active') throw new Error('ACTIVE_SELLER_REQUIRED');

    // Confirm plan and check target mode
    const { data: plan, error: pErr } = await (supabase as any)
      .from('plans')
      .select('id, name, target_mode, amount_monthly, promo_amount_monthly, is_promo_active, promo_ring_key, currency_code, is_active')
      .eq('id', input.planId)
      .maybeSingle();

    if (pErr || !plan || !plan.is_active) throw new Error('PLAN_NOT_FOUND_OR_INACTIVE');
    if (plan.target_mode !== seller.mode) {
      throw new Error(`MODE_MISMATCH: Plan is for ${plan.target_mode} sellers, but your showroom is ${seller.mode}.`);
    }

    // Enforce upgrades on the server, not only in the plan-card UI.
    const quotaKey = seller.mode === 'service' ? 'max_active_services' : 'max_active_listings';
    const { data: requestedQuota, error: requestedQuotaError } = await (supabase as any)
      .from('plan_entitlements')
      .select('int_value')
      .eq('plan_id', plan.id)
      .eq('key', quotaKey)
      .maybeSingle();
    if (requestedQuotaError) throw requestedQuotaError;
    const requestedLimit = requestedQuota?.int_value;
    if (typeof requestedLimit !== 'number' || requestedLimit <= 0) {
      throw new Error('PLAN_LIMIT_NOT_CONFIGURED: This plan does not have a valid active listing/service limit yet.');
    }

    const nowIso = new Date().toISOString();
    const { data: currentSubscriptions, error: currentSubscriptionError } = await (supabase as any)
      .from('seller_subscriptions')
      .select('id, plan_id, plans(id, name, amount_monthly, currency_code, plan_entitlements(int_value,key))')
      .eq('seller_id', seller.id)
      .eq('status', 'active')
      .lte('starts_at', nowIso)
      .or(`expires_at.is.null,expires_at.gt.${nowIso}`)
      .order('expires_at', { ascending: false, nullsFirst: false })
      .limit(1);
    if (currentSubscriptionError) throw currentSubscriptionError;
    const currentSubscription = currentSubscriptions?.[0] as any;
    if (currentSubscription) {
      if (currentSubscription.plan_id === plan.id) {
        throw new Error('PLAN_ALREADY_ACTIVE: Your current plan is already activated.');
      }
      const currentPlan = currentSubscription.plans;
      const currentLimit = (currentPlan?.plan_entitlements ?? []).find((item: any) => item.key === quotaKey)?.int_value;
      if (plan.currency_code !== currentPlan?.currency_code || typeof currentLimit !== 'number' || requestedLimit <= currentLimit || Number(plan.amount_monthly) <= Number(currentPlan.amount_monthly)) {
        throw new Error('UPGRADE_REQUIRED: You can only purchase a higher plan than your currently active plan.');
      }
    }

    const { data: pendingSubmissions, error: pendingError } = await (supabase as any)
      .from('payment_submissions')
      .select('id')
      .eq('seller_id', seller.id)
      .in('status', ['pending', 'processing', 'awaiting_approval'])
      .limit(1);
    if (pendingError) throw pendingError;
    if (pendingSubmissions?.length) throw new Error('SUBMISSION_ALREADY_PROCESSING: Your current plan submission is still being processed or awaiting approval.');

    let submissionAmount = plan.is_promo_active && plan.promo_amount_monthly != null
      ? Number(plan.promo_amount_monthly)
      : Number(plan.amount_monthly);

    // If partial coin payment with active reservation, verify and set remaining cash amount
    if (input.coinReservationId) {
      const { data: resData, error: resErr } = await (supabase as any)
        .from('subscription_coin_reservations')
        .select('*')
        .eq('id', input.coinReservationId)
        .eq('seller_id', seller.id)
        .eq('plan_id', plan.id)
        .eq('status', 'reserved')
        .maybeSingle();

      if (resErr || !resData) {
        throw new Error('INVALID_COIN_RESERVATION: Active coin reservation not found or expired.');
      }
      submissionAmount = Number(resData.remaining_cash_amount);
    }

    const ref = `OM-SUB-${Date.now().toString(36).toUpperCase()}-${Math.random().toString(36).substring(2, 6).toUpperCase()}`;
    const autoActivateAt = new Date(Date.now() + input.delayMinutes * 60 * 1000).toISOString();

    const { data: submission, error: insErr } = await (supabase as any)
      .from('payment_submissions')
      .insert({
        seller_id: seller.id,
        plan_id: plan.id,
        account_id: input.accountId ?? null,
        proof_media_id: input.proofMediaId ?? null,
        coin_reservation_id: input.coinReservationId ?? null,
        amount: submissionAmount,
        currency_code: plan.currency_code,
        reference: ref,
        status: 'processing',
        processing_started_at: new Date().toISOString(),
        auto_activate_at: autoActivateAt,
      })
      .select('*, plans(name, code, target_mode), receiving_bank_accounts(*)')
      .single();

    if (insErr) throw insErr;
    return submission;
  });

/**
 * Command Center: List payment submissions with search & status filters.
 */
export const adminGetPaymentSubmissionsFn = createServerFn({ method: 'GET' })
  .middleware([requireSupabaseAuth])
  .validator((input: { status?: string; search?: string } | undefined) => input)
  .handler(async ({ context, data: input }) => {
    const supabase = context.supabase;
    const adminCheck = await (supabase as any).rpc('is_admin');
    if (!adminCheck.data) throw new Error('ADMIN_REQUIRED');

    let query = (supabase as any)
      .from('payment_submissions')
      .select(`
        id, reference, amount, currency_code, status, processing_started_at, auto_activate_at, processing_completed_at, activated_at, review_note, created_at,
        sellers(id, mode, storefronts(display_name, slug)),
        plans(id, name, code, target_mode),
        receiving_bank_accounts(bank_name, account_number, account_name),
        media_assets:proof_media_id(id, storage_path, mime_type, cloudinary_public_id, resource_type, delivery_type)
      `)
      .order('created_at', { ascending: false })
      .limit(50);

    if (input?.status && input.status !== 'all') {
      query = query.eq('status', input.status);
    }
    if (input?.search?.trim()) {
      query = query.ilike('reference', `%${input.search.trim()}%`);
    }

    const { data, error } = await query;
    if (error) throw error;

    const { readCloudinaryConfig, signedDeliveryUrl } = await import('@/lib/cloudinary.server');
    const cfg = readCloudinaryConfig();

    const submissions = await Promise.all(
      (data ?? []).map(async (sub: any) => {
        let proof_url: string | null = null;
        const asset = sub.media_assets;
        if (cfg && asset?.cloudinary_public_id && asset.resource_type) {
          try {
            proof_url = await signedDeliveryUrl(cfg, {
              publicId: asset.cloudinary_public_id,
              resourceType: asset.resource_type,
              size: 'detail',
              deliveryType: asset.delivery_type,
            });
          } catch {}
        }
        return {
          ...sub,
          proof_url,
        };
      })
    );

    return submissions;
  });

/**
 * Command Center: Manually approve and activate a subscription submission.
 */
export const adminApproveSubmissionFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .validator(z.object({ submissionId: z.string().uuid(), reason: z.string().default('Administrator verified payment') }))
  .handler(async ({ context, data: input }) => {
    const supabase = context.supabase;
    const userId = context.userId;

    // Verify administrator access on the server before calling the privileged RPC.
    const adminCheck = await (supabase as any).rpc('is_admin');
    if (adminCheck.error) throw adminCheck.error;
    if (!adminCheck.data) throw new Error('ADMIN_REQUIRED');

    const { data, error } = await (supabase as any).rpc('activate_subscription_submission', {
      p_submission_id: input.submissionId,
      p_actor_id: userId,
      p_reason: input.reason,
    });

    if (error) throw error;
    return { success: true, subscriptionId: data };
  });

/**
 * Command Center: Reject a submission with reason.
 */
export const adminRejectSubmissionFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .validator(z.object({ submissionId: z.string().uuid(), reason: z.string().min(3) }))
  .handler(async ({ context, data: input }) => {
    const supabase = context.supabase;
    const userId = context.userId;
    const adminCheck = await (supabase as any).rpc('is_admin');
    if (adminCheck.error) throw adminCheck.error;
    if (!adminCheck.data) throw new Error('ADMIN_REQUIRED');

    const { data, error } = await (supabase as any)
      .from('payment_submissions')
      .update({
        status: 'rejected',
        review_note: input.reason,
        reviewed_by: userId,
        updated_at: new Date().toISOString(),
      })
      .eq('id', input.submissionId)
      .select();

    if (error) throw error;
    return { success: true, submission: data };
  });

/**
 * Command Center: Save (create or update) a receiving bank account.
 */
export const adminSaveBankAccountFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .validator(
    z.object({
      id: z.string().uuid().optional(),
      bankName: z.string().min(2),
      accountName: z.string().min(2),
      accountNumber: z.string().min(5),
      currencyCode: z.string().default('NGN'),
      countryCode: z.string().nullable().optional(),
      instructions: z.string().optional().nullable(),
      isActive: z.boolean().default(true),
      sortOrder: z.number().default(0),
    })
  )
  .handler(async ({ context, data: input }) => {
    const supabase = context.supabase;

    const row = {
      bank_name: input.bankName,
      account_name: input.accountName,
      account_number: input.accountNumber,
      currency_code: input.currencyCode,
      country_code: input.countryCode || null,
      instructions: input.instructions || null,
      is_active: input.isActive,
      sort_order: input.sortOrder,
      updated_at: new Date().toISOString(),
    };

    if (input.id) {
      const { data, error } = await (supabase as any).from('receiving_bank_accounts').update(row).eq('id', input.id).select().single();
      if (error) throw error;
      return data;
    } else {
      const { data, error } = await (supabase as any).from('receiving_bank_accounts').insert(row).select().single();
      if (error) throw error;
      return data;
    }
  });

/**
 * Command Center: Delete a receiving bank account.
 */
export const adminDeleteBankAccountFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .validator(z.object({ id: z.string().uuid() }))
  .handler(async ({ context, data: input }) => {
    const supabase = context.supabase;

    const { error } = await (supabase as any).from('receiving_bank_accounts').delete().eq('id', input.id);
    if (error) throw error;
    return { success: true };
  });

/**
 * Command Center: Get configurable automatic payment approval settings.
 */
export const adminGetPaymentAutoApprovalConfigFn = createServerFn({ method: 'GET' })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const supabase = context.supabase;
    const adminCheck = await (supabase as any).rpc('is_admin');
    if (!adminCheck.data) throw new Error('ADMIN_REQUIRED');

    const { data, error } = await (supabase as any).rpc('get_payment_auto_approval_config');
    if (error) throw error;
    return data;
  });

/**
 * Command Center: Save configurable automatic payment approval settings.
 */
export const adminSavePaymentAutoApprovalConfigFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .validator(
    z.object({
      enabled: z.boolean(),
      hours: z.number().min(0).max(168).default(0),
      minutes: z.number().min(0).max(59).default(0),
      seconds: z.number().min(0).max(59).default(0),
    })
  )
  .handler(async ({ context, data: input }) => {
    const supabase = context.supabase;
    const adminCheck = await (supabase as any).rpc('is_admin');
    if (!adminCheck.data) throw new Error('ADMIN_REQUIRED');

    const totalSeconds = input.hours * 3600 + input.minutes * 60 + input.seconds;
    if (totalSeconds <= 0) {
      throw new Error('DURATION_MUST_BE_GREATER_THAN_ZERO: Please specify at least 1 second.');
    }
    if (totalSeconds > 604800) {
      throw new Error('DURATION_TOO_LARGE: Maximum duration is 7 days (168 hours).');
    }

    const { data, error } = await (supabase as any).rpc('set_payment_auto_approval_config', {
      p_enabled: input.enabled,
      p_duration_seconds: totalSeconds,
      p_hours: input.hours,
      p_minutes: input.minutes,
      p_seconds: input.seconds,
    });
    if (error) throw error;
    return data;
  });
