import { createFileRoute, Link } from '@tanstack/react-router';
import { useMemo, useState } from 'react';
import { keepPreviousData, useQuery, useQueryClient } from '@tanstack/react-query';
import { BadgeCheck, ExternalLink, HeadphonesIcon, ShieldCheck } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { AdminHeader, Pager, adminSelect } from '@/components/AdminUI';
import { PAGE_SIZE, fmtDate } from '@/lib/admin';
import { parseDbError } from '@/lib/db-errors';
import { formatMoney } from '@/lib/format';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/users')({
  head: () => pageHead('Users and sellers', 'Manage accounts, sellers and plans.', { noindex: true }),
  component: UsersPage,
});

interface PlanOption {
  id: string;
  name: string;
  target_mode?: string | null;
  amount_monthly?: number | string | null;
  currency_code?: string | null;
}

interface SellerExtraInfo {
  is_verified: boolean;
  slug: string | null;
  subscription_status: string | null;
  subscription_expires_at: string | null;
}

type RoleFilter = 'all' | 'product' | 'service' | 'buyer' | 'admin';

function UsersPage() {
  const [q, setQ] = useState('');
  const [roleFilter, setRoleFilter] = useState<RoleFilter>('all');
  const [page, setPage] = useState(0);

  const { data, error } = useQuery({
    queryKey: ['admin-accounts', q, page],
    placeholderData: keepPreviousData,
    queryFn: async () => {
      const r = await supabase.rpc('admin_list_accounts', {
        p_q: q,
        p_limit: PAGE_SIZE,
        p_offset: page * PAGE_SIZE,
      });
      if (r.error) throw r.error;
      return r.data ?? [];
    },
  });

  const { data: plans = [] } = useQuery<PlanOption[]>({
    queryKey: ['admin-plans-active'],
    queryFn: async () =>
      ((await (supabase.from('plans') as any)
        .select('id,name,target_mode,amount_monthly,currency_code')
        .eq('is_active', true)
        .order('sort_order')).data as PlanOption[]) ?? [],
  });

  const sellerIds = useMemo(
    () => (data ?? []).map((u: any) => u.seller_id).filter(Boolean) as string[],
    [data]
  );

  const { data: sellerExtras = {} } = useQuery<Record<string, SellerExtraInfo>>({
    queryKey: ['admin-seller-extras', sellerIds.join(',')],
    enabled: sellerIds.length > 0,
    queryFn: async () => {
      const [sellersRes, storesRes, subsRes] = await Promise.all([
        supabase.from('sellers').select('id,is_verified').in('id', sellerIds),
        supabase.from('storefronts').select('seller_id,slug').in('seller_id', sellerIds),
        supabase
          .from('seller_subscriptions')
          .select('seller_id,status,expires_at')
          .in('seller_id', sellerIds)
          .eq('status', 'active'),
      ]);
      const map: Record<string, SellerExtraInfo> = {};
      for (const id of sellerIds) {
        map[id] = {
          is_verified: false,
          slug: null,
          subscription_status: null,
          subscription_expires_at: null,
        };
      }
      for (const s of sellersRes.data ?? []) {
        if (map[s.id]) map[s.id].is_verified = Boolean(s.is_verified);
      }
      for (const st of storesRes.data ?? []) {
        if (map[st.seller_id]) map[st.seller_id].slug = st.slug;
      }
      for (const sub of subsRes.data ?? []) {
        if (map[sub.seller_id]) {
          map[sub.seller_id].subscription_status = sub.status;
          map[sub.seller_id].subscription_expires_at = sub.expires_at;
        }
      }
      return map;
    },
  });

  const filteredData = useMemo(() => {
    if (!data) return [];
    return data.filter((u: any) => {
      if (roleFilter === 'all') return true;
      if (roleFilter === 'admin') return Boolean(u.is_admin);
      if (roleFilter === 'buyer') return !u.seller_id;
      if (roleFilter === 'product') return u.seller_id && u.mode === 'product';
      if (roleFilter === 'service') return u.seller_id && u.mode === 'service';
      return true;
    });
  }, [data, roleFilter]);

  return (
    <main>
      <AdminHeader
        title="User and Seller Management"
        description="Accounts, seller identities, verification state, status and mode-compatible plan assignment. Suspensions and plan changes require a reason and are audited."
      />

      <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
        <Input
          aria-label="Search accounts"
          placeholder="Search email, name or showroom"
          value={q}
          onChange={(e) => {
            setQ(e.target.value);
            setPage(0);
          }}
          className="max-w-sm"
        />

        <div className="flex flex-wrap items-center gap-1.5">
          {(
            [
              { id: 'all', label: 'All' },
              { id: 'product', label: 'Product Sellers' },
              { id: 'service', label: 'Service Providers' },
              { id: 'buyer', label: 'Buyers' },
              { id: 'admin', label: 'Admins' },
            ] as const
          ).map((tab) => (
            <button
              key={tab.id}
              type="button"
              onClick={() => setRoleFilter(tab.id)}
              className={`rounded-full px-3 py-1 text-xs font-semibold transition ${
                roleFilter === tab.id
                  ? 'bg-primary text-primary-foreground'
                  : 'bg-secondary text-muted-foreground hover:text-foreground'
              }`}
            >
              {tab.label}
            </button>
          ))}
        </div>
      </div>

      {error && <p role="alert" className="mb-4 text-sm text-destructive">{parseDbError(error).message}</p>}

      <ul className="divide-y rounded-xl border bg-card">
        {filteredData.map((u: any) => (
          <AccountRow
            key={u.user_id}
            u={u}
            plans={plans}
            extra={u.seller_id ? sellerExtras[u.seller_id] : undefined}
          />
        ))}
        {data && !filteredData.length && (
          <li className="px-4 py-8 text-center text-sm text-muted-foreground">No accounts found.</li>
        )}
      </ul>
      {data && <Pager page={page} total={Number(data[0]?.total_count ?? 0)} size={PAGE_SIZE} onPage={setPage} />}
    </main>
  );
}

function AccountRow({
  u,
  plans,
  extra,
}: {
  u: any;
  plans: PlanOption[];
  extra?: SellerExtraInfo;
}) {
  const qc = useQueryClient();
  const [reason, setReason] = useState('');
  const [plan, setPlan] = useState('');
  const [months, setMonths] = useState('12');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const [msg, setMsg] = useState('');
  const [open, setOpen] = useState(false);

  // Strict mode-compatible plans: Product sellers only see product plans; Service providers only see service plans
  const compatiblePlans = useMemo(
    () => plans.filter((p) => !p.target_mode || p.target_mode === u.mode),
    [plans, u.mode]
  );

  const run = async (fn: () => PromiseLike<{ error: unknown }>, done: string) => {
    setBusy(true);
    setErr('');
    setMsg('');
    const r = await fn();
    setBusy(false);
    if (r.error) setErr(parseDbError(r.error).message);
    else {
      setMsg(done);
      void qc.invalidateQueries({ queryKey: ['admin-accounts'] });
      void qc.invalidateQueries({ queryKey: ['admin-seller-extras'] });
    }
  };

  const expires = () => {
    const d = new Date();
    d.setMonth(d.getMonth() + Math.max(1, Number(months) || 1));
    return d.toISOString();
  };

  const isSubActive =
    extra?.subscription_status === 'active' &&
    (!extra.subscription_expires_at || new Date(extra.subscription_expires_at).getTime() > Date.now());

  return (
    <li className="px-4 py-3.5 text-sm">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 space-y-1">
          <div className="flex flex-wrap items-center gap-2">
            <p className="truncate font-semibold">{u.display_name || u.email}</p>
            {u.is_admin && (
              <span className="rounded-full bg-primary/15 px-2 py-0.5 text-[10px] font-bold uppercase text-primary">
                Admin
              </span>
            )}
            {u.seller_id ? (
              <span className="rounded-full bg-secondary px-2 py-0.5 text-[10px] font-semibold uppercase text-foreground">
                {u.mode === 'service' ? 'Service Provider' : 'Product Seller'}
              </span>
            ) : (
              <span className="rounded-full bg-muted px-2 py-0.5 text-[10px] font-medium uppercase text-muted-foreground">
                Buyer
              </span>
            )}
            {u.seller_id && extra?.is_verified && (
              <span className="inline-flex items-center gap-1 rounded-full bg-emerald-500/15 px-2 py-0.5 text-[10px] font-bold text-emerald-700">
                <BadgeCheck className="size-3" />
                Verified
              </span>
            )}
          </div>

          <p className="truncate text-xs text-muted-foreground">
            {u.email} · joined {fmtDate(u.created_at)}
          </p>

          {u.seller_id && (
            <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-muted-foreground">
              <span>
                Showroom:{' '}
                {extra?.slug ? (
                  <Link
                    to="/s/$slug"
                    params={{ slug: extra.slug }}
                    className="inline-flex items-center gap-1 font-semibold text-primary hover:underline"
                  >
                    {u.store_name ?? extra.slug}
                    <ExternalLink className="size-3" />
                  </Link>
                ) : (
                  <strong className="text-foreground">{u.store_name ?? 'No showroom'}</strong>
                )}
              </span>
              <span>
                Status:{' '}
                <strong className={u.seller_status === 'active' ? 'text-emerald-600' : 'text-destructive'}>
                  {u.seller_status}
                </strong>
              </span>
              <span>
                Plan: <strong className="text-foreground">{u.plan_name ?? 'None'}</strong>
                {isSubActive && extra?.subscription_expires_at
                  ? ` (expires ${fmtDate(extra.subscription_expires_at)})`
                  : extra?.subscription_expires_at
                  ? ' (expired)'
                  : ''}
              </span>
            </div>
          )}
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {u.seller_id && (
            <Button size="sm" variant="outline" onClick={() => setOpen(!open)}>
              {open ? 'Close' : 'Manage Seller'}
            </Button>
          )}
        </div>
      </div>

      {open && u.seller_id && (
        <div className="mt-3 space-y-3 rounded-lg border bg-muted/20 p-3.5">
          <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
            <span className="font-semibold text-muted-foreground">
              Seller Mode: <strong className="uppercase text-foreground">{u.mode}</strong> (only {u.mode} subscription plans can be assigned)
            </span>
            <div className="flex flex-wrap items-center gap-3">
              <Link
                to="/admin/verification"
                className="inline-flex items-center gap-1 font-semibold text-primary hover:underline"
              >
                <ShieldCheck className="size-3.5" />
                <span>Verification Queue</span>
              </Link>
              <Link
                to="/admin/support"
                className="inline-flex items-center gap-1 font-semibold text-primary hover:underline"
              >
                <HeadphonesIcon className="size-3.5" />
                <span>Support Cases</span>
              </Link>
            </div>
          </div>

          <Input
            aria-label="Reason"
            placeholder="Administrative reason (required for audit log)"
            value={reason}
            onChange={(e) => setReason(e.target.value)}
          />

          <div className="flex flex-wrap gap-2">
            {u.seller_status === 'active' ? (
              <Button
                size="sm"
                variant="outline"
                disabled={busy}
                onClick={() =>
                  void run(
                    () =>
                      supabase.rpc('admin_set_seller_status', {
                        p_seller: u.seller_id,
                        p_status: 'suspended',
                        p_reason: reason,
                      }),
                    'Seller suspended'
                  )
                }
              >
                Suspend seller
              </Button>
            ) : (
              <Button
                size="sm"
                disabled={busy}
                onClick={() =>
                  void run(
                    () =>
                      supabase.rpc('admin_set_seller_status', {
                        p_seller: u.seller_id,
                        p_status: 'active',
                        p_reason: reason,
                      }),
                    'Seller reactivated'
                  )
                }
              >
                Reactivate seller
              </Button>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <select
              aria-label="Plan"
              className={adminSelect}
              value={plan}
              onChange={(e) => setPlan(e.target.value)}
            >
              <option value="">Choose {u.mode === 'service' ? 'service' : 'product'} plan</option>
              {compatiblePlans.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.name}
                  {p.amount_monthly != null
                    ? ` (${formatMoney(p.amount_monthly, p.currency_code ?? 'NGN')}/mo)`
                    : ''}
                </option>
              ))}
            </select>
            <Input
              aria-label="Months"
              type="number"
              min={1}
              className="w-24"
              value={months}
              onChange={(e) => setMonths(e.target.value)}
            />
            <span className="text-xs text-muted-foreground">months</span>
            <Button
              size="sm"
              disabled={busy || !plan}
              onClick={() =>
                void run(
                  () =>
                    supabase.rpc('admin_subscription_change', {
                      p_seller: u.seller_id,
                      p_plan: plan,
                      p_expires: expires(),
                      p_reason: reason,
                    }),
                  'Plan assigned'
                )
              }
            >
              Assign plan
            </Button>
          </div>
          {err && <p role="alert" className="text-sm text-destructive">{err}</p>}
          {msg && <p role="status" className="text-sm text-primary">{msg}</p>}
        </div>
      )}
    </li>
  );
}
