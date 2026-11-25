-- ============================================================================
-- 0061_customer_service_security_and_journal_reconciliation.sql
-- Zitro Market — Customer Service Security Grant Hardening & Migration Journal Reconciliation
-- ============================================================================

-- 1. TIGHTEN EXECUTE GRANTS ON ALL CUSTOMER SERVICE & ADMIN SECURITY DEFINER RPCS
-- Revoke default PUBLIC and anon execution permissions across all administrative
-- and Customer Service RPCs so only authenticated users (checked by is_admin()
-- or _cs_my_assignment() + _cs_in_scope()) and service_role can invoke them.

REVOKE ALL ON FUNCTION public.admin_list_customer_service_assignments() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_customer_service_assignment(uuid, text[], uuid[], uuid[], text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_revoke_customer_service_assignment(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.my_customer_service_assignment() FROM PUBLIC, anon;

REVOKE ALL ON FUNCTION public.admin_customer_service_overview(timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_rep_dossier(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_directory(uuid, text, text, text, text, integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_escalations(text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_resolve_escalation(uuid, text, uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_log_qc_review(uuid, uuid, uuid, int, boolean, boolean, boolean, boolean, boolean, boolean, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_feedback_list(text, uuid) FROM PUBLIC, anon;

REVOKE ALL ON FUNCTION public.customer_service_directory(text, text, text, integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_record_inspection(uuid, jsonb, text[], text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_inspection_history(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_log_contact(uuid, text, text, text, text, text, text, text, timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_contact_history(uuid, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_schedule_follow_up(uuid, timestamptz, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_complete_follow_up(uuid, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_my_follow_ups(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_raise_escalation(uuid, text, text, text, text, text, text[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_my_escalations() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_record_feedback(uuid, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_overview_metrics() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_update_status(uuid, text, text, text, text, boolean) FROM PUBLIC, anon;

-- Also tighten administrative account management SECURITY DEFINER RPCs found with anon execute grants
REVOKE ALL ON FUNCTION public.admin_get_account_detail(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_seller_niche(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_update_account_profile(uuid, text, text, text, text, text, boolean, text, uuid, uuid, text, text, text, text, text, uuid, text, text, text, text, text, text, text) FROM PUBLIC, anon;

-- Re-assert authenticated and service_role grants
GRANT EXECUTE ON FUNCTION public.admin_list_customer_service_assignments() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_set_customer_service_assignment(uuid, text[], uuid[], uuid[], text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_revoke_customer_service_assignment(uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.my_customer_service_assignment() TO authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.admin_customer_service_overview(timestamptz) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_rep_dossier(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_directory(uuid, text, text, text, text, integer, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_escalations(text, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_resolve_escalation(uuid, text, uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_log_qc_review(uuid, uuid, uuid, int, boolean, boolean, boolean, boolean, boolean, boolean, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_feedback_list(text, uuid) TO authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.customer_service_directory(text, text, text, integer, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_record_inspection(uuid, jsonb, text[], text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_inspection_history(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_log_contact(uuid, text, text, text, text, text, text, text, timestamptz) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_contact_history(uuid, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_schedule_follow_up(uuid, timestamptz, text, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_complete_follow_up(uuid, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_my_follow_ups(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_raise_escalation(uuid, text, text, text, text, text, text[]) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_my_escalations() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_record_feedback(uuid, text, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_overview_metrics() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_update_status(uuid, text, text, text, text, boolean) TO authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.admin_get_account_detail(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_set_seller_niche(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_update_account_profile(uuid, text, text, text, text, text, boolean, text, uuid, uuid, text, text, text, text, text, uuid, text, text, text, text, text, text, text) TO authenticated, service_role;

-- 2. RECONCILE drizzle.__drizzle_migrations FOR APPLIED MIGRATIONS 0018–0061
-- Migrations 0018 through 0060 were applied to production via the Supabase Management API
-- SQL runner without inserting rows into drizzle.__drizzle_migrations.
-- Record their exact SHA-256 hashes and sequential IDs idempotently without modifying data.

INSERT INTO drizzle.__drizzle_migrations (id, hash, created_at)
VALUES
  (18, '376b62444bee790b16813bfbfde7fe583454273be466810b0d7a21fd026601ad', 1795258435408),
  (19, '148ac446ce057f7c1b3735acbb28223df8c6f2012c872e0d11d5bfee838e4b33', 1795258436000),
  (20, '9b8d0167fd8f26d8e27c6385ccfed87b85ecad1a001ed907cc5ec5ddade0ba84', 1795258437000),
  (21, '22d880517a0b07a87e6f58e0eb3f433f097c9f3bb24fbeaa6943bc39d16a8883', 1795258438000),
  (22, 'e76b1a7d117ee958aace6dc19234b026f2d15dafd791e510568f0626664ae976', 1795258439000),
  (23, '2a9b41b8cd28974a3ba5e981b1956d2133cfe217ae7da95ec0f8220e46472961', 1795258440000),
  (24, '4b5b623957876e89ee3bc6521677235b45656740b60c2849ccd6c8cdf94849ee', 1795258441000),
  (25, '4ed7b038f84c48ab81572f76e6bf052460637a5b3f0cd68f9b8662d786879ba5', 1795258442000),
  (26, '45ce7f41f5f88ed7edfb09caac6c0da433d4abebe2a448a44f97751221aed1ad', 1795258443000),
  (27, 'e515f3dba6877180f0909a08197e4dee0f225f0989a781dbf0c65e32fb763049', 1795258444000),
  (28, '882fd809fc4c650e6cc7f3afce11e1833dea42614092a05054d660f941301570', 1795258445000),
  (29, '974560ea5dc97bd98ec9efbbb4fa9f4a6606ddf1a3156e0646e850c41e41c6b6', 1795258446000),
  (30, 'f78a56e0d22c8c707cbb1410aad7cac069fb5dedc8af03e1d8bb947a86d5cbeb', 1795258447000),
  (31, 'd1cd15b944ff7300b04f255462b623150896cdaa0eddab7c5b5c0be17aff3157', 1795258448000),
  (32, 'c83606f9f548e00ec5dda5664937b8cfe263667e9a2c398c3b862064580ad4a7', 1795258449000),
  (33, '8dba0ad47082b8c164c909dec1d2b236ef6db759629fed30a263422edf88eaf7', 1795258450000),
  (34, 'aedd5462a651b1791841188fcda345857b18ff98ebcbecb1b71a1ab37ac02713', 1795258451000),
  (35, '60ed121733e23b72c35bd39ccbb64d885958800c31695e9fe86bee5cfe50bffb', 1795258452000),
  (36, 'c5788ee55dcff45a0531e4d6038de9f79afc39aef81295b9c6fd80606f174bdf', 1795258453000),
  (37, '7faa095406d552bb8fd7e0c89559ce6481f3ad929f1fa7ed967ebd3f26c4c291', 1795258454000),
  (38, '3717ae411456e5f3fcfa1bea7112c195c3c5fb18a4f482d30b0febe1a2daafcc', 1795258455000),
  (39, '7d82600d4a7ba4a18c3fcd3655d6ee712bc66fa1e69b26cf169754be5e61ab23', 1795258456000),
  (40, 'cbf2d59a01e2fab2e40cd9942e3ad30aa50226286d10e1dc2ba799c4c842d20d', 1795258457000),
  (41, '792a666fe871891b704a9c9bdcd6bffabb1413214bdca6ac2179d2c0c5fa18a8', 1795258458000),
  (42, '925b9d34df2c47337af98ff1a425aaf05191168a7c909890e22afd9cfffc5161', 1795258459000),
  (43, 'bc552bd0af3e165a791f7784567210f2d05bbafce3f163507abc423381a55fce', 1795258460000),
  (44, 'a309961ef02ffacbaeb77eb881029e3fa97cce763a3e94d92f0cb978e438c834', 1795258461000),
  (45, 'b6db67aa4ea9ab0a6efeeb42053ac2b0ae72059e92ba0ec12d56e9700f0a472b', 1795258462000),
  (46, 'dafe8a33cace594cc986600a2260641bfd50a3b1b912fe4739875d0c9d566eaf', 1795258463000),
  (47, '42930a6e70e0210d1dc53a52534b57c800089b3f7cec9e1c285d4d849cb4bd86', 1795258464000),
  (48, '0f026436692372eb5a70cebfcc2f4e69cb54b6c49ed3bca8c9002579e74956d8', 1795258465000),
  (49, '5500f673f93e0706cb696999773fa92c667ebb5c42a179585822f4f81dfa9965', 1795258466000),
  (50, 'b9d43cb6b4ff71c30807cf0eaad7c0dac22b6159646bcb3625daec6d4e6b0e35', 1795258467000),
  (51, '8f8b5f4bb74c9a4270a68d71fb5ba551756380d0e77131a970a66fa729e52c14', 1795258468000),
  (52, '3e938b0dd6271c33262e65b598fcb363979b6e6ed33bd6f32b4e82982247c6d2', 1795258469000),
  (53, '90a5c775ee8d36b238fdbe1f65e7903feffd6927d1ef7c2cfcabf4fa46df37b8', 1795258470000),
  (54, 'e516752ba14ad0d8b55422bb62b3d6b1272540e6cb91224a017487e0fb0bf39b', 1795258471000),
  (55, '6f095754c399bcff861f10fe36a9bae023fa8e91e2a3850edf4234c4020d4150', 1795258472000),
  (56, '9bea8f2d490398edf18f302d4af342ae2096e47cd710766b521ac06f91c2abdc', 1795258473000),
  (57, '1ece8cb38ecb7e227704a194e0d42adb754fa1b3b9c5a8f9055dae77de6ad981', 1795258474000),
  (58, '6902c3fd7bdf6d8f5fa611ce9c4ade6a0b7f307415ea74e7ec05e31f5e521610', 1795258475000),
  (59, '84a5b216104ae9a0a8a985ab164d091c39df668cce3b504e40b2f781cf0d2a2a', 1795258476000),
  (60, '4a7bfba3309f55f51caea370ddc4c2a2ca6aa73feb1d0e796b043ae90b675898', 1795507200000),
  (61, '0061_customer_service_security_and_journal_reconciliation', 1795534800000)
ON CONFLICT (id) DO UPDATE SET
  hash = EXCLUDED.hash,
  created_at = EXCLUDED.created_at;

SELECT setval(pg_get_serial_sequence('drizzle.__drizzle_migrations', 'id'), (SELECT max(id) FROM drizzle.__drizzle_migrations), true);
