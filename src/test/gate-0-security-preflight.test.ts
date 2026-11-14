import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';

describe('Phase 3 Gate 0: Opening Security Preflight (B1 & B2)', () => {
  const migrationPath = path.resolve('drizzle/migrations/0051_gate_0_security_preflight.sql');
  const migrationSql = fs.readFileSync(migrationPath, 'utf8');

  it('Migration 0051 artifact exists and is committed to migrations directory', () => {
    expect(fs.existsSync(migrationPath)).toBe(true);
    expect(migrationSql).toContain('Migration 0051: Phase 3 Gate 0 Opening Security Preflight');
  });

  describe('B1: Protect get_or_create_wallet', () => {
    it('enforces anonymous rejection in get_or_create_wallet', () => {
      expect(migrationSql).toContain("current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon'");
      expect(migrationSql).toContain("ACCESS_DENIED: Anonymous callers cannot access or initialize wallets");
    });

    it('enforces ordinary authenticated caller ownership (auth.uid() = p_user_id)', () => {
      expect(migrationSql).toContain("coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false)");
      expect(migrationSql).toContain("auth.uid() IS NULL OR auth.uid() <> p_user_id");
      expect(migrationSql).toContain("ACCESS_DENIED: You cannot access or initialize another user''s wallet");
    });

    it('revokes EXECUTE from PUBLIC and anon on get_or_create_wallet', () => {
      expect(migrationSql).toContain('REVOKE ALL ON FUNCTION public.get_or_create_wallet(uuid) FROM PUBLIC, anon;');
      expect(migrationSql).toContain('GRANT EXECUTE ON FUNCTION public.get_or_create_wallet(uuid) TO authenticated, service_role;');
    });

    it('enforces fixed search_path = public, pg_temp on get_or_create_wallet', () => {
      expect(migrationSql).toContain('SET search_path = public, pg_temp');
    });
  });

  describe('B2: Protect reservation idempotency in reserve_coins', () => {
    it('enforces ownership verification on existing idempotency key match', () => {
      expect(migrationSql).toContain('IF v_res.user_id <> p_user_id THEN');
      expect(migrationSql).toContain("RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: Idempotency key belongs to another user'");
    });

    it('enforces parameter matching (seller, plan, amount, payment mode) on existing idempotency key match', () => {
      expect(migrationSql).toContain('IF v_res.seller_id IS DISTINCT FROM p_seller_id THEN');
      expect(migrationSql).toContain("RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Existing reservation has different seller showroom'");

      expect(migrationSql).toContain('IF v_res.plan_id <> p_plan_id THEN');
      expect(migrationSql).toContain("RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Existing reservation has different subscription plan'");

      expect(migrationSql).toContain('IF v_res.coin_amount <> p_coin_amount THEN');
      expect(migrationSql).toContain("RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Existing reservation has different coin amount'");

      expect(migrationSql).toContain('IF v_res.payment_mode <> p_payment_mode THEN');
      expect(migrationSql).toContain("RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Existing reservation has different payment mode'");
    });

    it('preserves valid identical retries for the original user and transaction parameters', () => {
      expect(migrationSql).toContain('-- Genuine identical retry: return safely');
      expect(migrationSql).toContain('RETURN v_res;');
    });
  });

  describe('Migration Replay Authority & Tracking', () => {
    it('registers migration 20261114123500 in schema_migrations', () => {
      expect(migrationSql).toContain("INSERT INTO supabase_migrations.schema_migrations (version, name)");
      expect(migrationSql).toContain("'20261114123500', 'gate_0_security_preflight'");
    });
  });
});
