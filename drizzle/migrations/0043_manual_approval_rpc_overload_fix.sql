-- 0043_manual_approval_rpc_overload_fix.sql
-- Fix PostgREST ambiguity in manual payment approval.
--
-- The 4-argument implementation has a DEFAULT for p_is_system, so it already
-- accepts the 3 named arguments used by the existing admin application.
-- A separate 3-argument SQL wrapper made PostgREST unable to choose a
-- candidate when the admin calls activate_subscription_submission with
-- p_submission_id, p_actor_id and p_reason.
--
-- Remove only the redundant wrapper. The 4-argument function retains the
-- manual-admin authorization checks when p_is_system is omitted (false).

DROP FUNCTION IF EXISTS public.activate_subscription_submission(uuid, uuid, text);

-- Ensure the remaining implementation stays callable by authenticated admins
-- and the trusted server-side service role, but not anonymous users.
REVOKE ALL ON FUNCTION public.activate_subscription_submission(uuid, uuid, text, boolean)
  FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.activate_subscription_submission(uuid, uuid, text, boolean)
  TO authenticated, service_role;

-- Ask PostgREST to refresh its function signature cache immediately.
NOTIFY pgrst, 'reload schema';
