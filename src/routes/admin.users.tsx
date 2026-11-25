import { createFileRoute, Link } from '@tanstack/react-router';
import { useMemo, useState } from 'react';
import { keepPreviousData, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  BadgeCheck,
  Building2,
  Calendar,
  ExternalLink,
  Eye,
  HeadphonesIcon,
  Layers,
  MapPin,
  RefreshCw,
  Search,
  ShieldAlert,
  ShieldCheck,
  User,
  Wrench,
} from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { AdminHeader, Pager, adminSelect } from '@/components/AdminUI';
import { PAGE_SIZE, fmtDate } from '@/lib/admin';
import { parseDbError } from '@/lib/db-errors';
import { formatMoney } from '@/lib/format';
import { pageHead } from '@/lib/seo';
import { AdminAccountDetailDrawer } from '@/components/admin/AdminAccountDetailDrawer';
import { AdminDiscoveryOversight } from '@/components/admin/AdminDiscoveryOversight';
import { CustomerServiceAssignments } from '@/components/admin/CustomerServiceAssignments';
import type { AdminAccountV2Item } from '@/lib/admin.functions';

export const Route = createFileRoute('/admin/users')({
  head: () => pageHead('Users and sellers', 'Manage accounts, sellers, taxonomy and discovery policy.', { noindex: true }),
  component: UsersPage,
});

interface PlanOption {
  id: string;
  name: string;
  target_mode?: string | null;
  amount_monthly?: number | string | null;
  currency_code?: string | null;
}

type RoleFilter = 'all' | 'product' | 'service' | 'marketer' | 'buyer' | 'admin';
type AdminViewTab = 'accounts' | 'discovery_oversight' | 'customer_service';

function UsersPage() {
  const qc = useQueryClient();
  const [viewTab, setViewTab] = useState<AdminViewTab>('accounts');
  const [q, setQ] = useState('');
  const [roleFilter, setRoleFilter] = useState<RoleFilter>('all');
  const [page, setPage] = useState(0);

  // Selected account for deep dossier drawer
  const [selectedAccountId, setSelectedAccountId] = useState<string | null>(null);
  const [isDrawerOpen, setIsDrawerOpen] = useState(false);

  const { data: accounts = [], error, isLoading, refetch } = useQuery<AdminAccountV2Item[]>({
    queryKey: ['admin-accounts-v2', roleFilter, q, page],
    placeholderData: keepPreviousData,
    queryFn: async () => {
      const term = q.trim();
      const { data, error: rpcError } = await (supabase as any).rpc('admin_list_accounts_v2', {
        p_role: roleFilter,
        p_limit: PAGE_SIZE,
        p_offset: page * PAGE_SIZE,
        p_q: term,
        p_search: term || null,
      });
      if (rpcError) throw rpcError;
      return (data ?? []) as AdminAccountV2Item[];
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

  const totalCount = Number(accounts[0]?.total_count ?? 0);

  const handleOpenAccount = (accountId: string) => {
    setSelectedAccountId(accountId);
    setIsDrawerOpen(true);
  };

  return (
    <main className="space-y-6">
      <AdminHeader
        title="User & Seller Command Center"
        description="Unified account management, live subscription governance, commercial niche assignment, listing taxonomy repair, and discovery policy intelligence."
      />

      {/* Primary Top View Mode Switcher */}
      <div className="flex flex-wrap items-center gap-2 border-b pb-3">
        <button
          type="button"
          onClick={() => setViewTab('accounts')}
          className={`flex items-center gap-1.5 rounded-lg px-3.5 py-2 text-xs font-bold transition ${
            viewTab === 'accounts'
              ? 'bg-primary text-primary-foreground shadow-xs'
              : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
          }`}
        >
          <User className="size-4" />
          <span>Accounts & Sellers Directory</span>
        </button>

        <button
          type="button"
          onClick={() => setViewTab('discovery_oversight')}
          className={`flex items-center gap-1.5 rounded-lg px-3.5 py-2 text-xs font-bold transition ${
            viewTab === 'discovery_oversight'
              ? 'bg-primary text-primary-foreground shadow-xs'
              : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
          }`}
        >
          <Layers className="size-4" />
          <span>Operational Discovery Oversight</span>
        </button>

        <button
          type="button"
          onClick={() => setViewTab('customer_service')}
          className={`flex items-center gap-1.5 rounded-lg px-3.5 py-2 text-xs font-bold transition ${
            viewTab === 'customer_service'
              ? 'bg-primary text-primary-foreground shadow-xs'
              : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
          }`}
        >
          <HeadphonesIcon className="size-4" />
          <span>Customer Service</span>
        </button>
      </div>

      {viewTab === 'customer_service' ? (
        <CustomerServiceAssignments />
      ) : viewTab === 'discovery_oversight' ? (
        <AdminDiscoveryOversight />
      ) : (
        <div className="space-y-4">
          {/* Search & Role Filters Bar */}
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="relative w-full max-w-sm">
              <Search className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-muted-foreground" />
              <Input
                aria-label="Search accounts"
                placeholder="Search email, name or showroom..."
                value={q}
                onChange={(e) => {
                  setQ(e.target.value);
                  setPage(0);
                }}
                className="pl-9 h-9 text-xs"
              />
            </div>

            <div className="flex flex-wrap items-center gap-1.5">
              {(
                [
                  { id: 'all', label: 'All Accounts' },
                  { id: 'product', label: 'Product Sellers' },
                  { id: 'service', label: 'Service Providers' },
                  { id: 'marketer', label: 'Marketers' },
                  { id: 'buyer', label: 'Buyers Only' },
                  { id: 'admin', label: 'Administrators' },
                ] as const
              ).map((tab) => (
                <button
                  key={tab.id}
                  type="button"
                  onClick={() => {
                    setRoleFilter(tab.id);
                    setPage(0);
                  }}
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

          {error && <p role="alert" className="text-sm text-destructive">{parseDbError(error).message}</p>}

          {/* Accounts Table List */}
          <ul className="divide-y rounded-xl border bg-card">
            {accounts.map((u) => (
              <AccountRow
                key={u.user_id}
                u={u}
                plans={plans}
                onOpenDossier={() => handleOpenAccount(u.user_id)}
                onRefresh={() => void refetch()}
              />
            ))}
            {!isLoading && accounts.length === 0 && (
              <li className="px-4 py-12 text-center text-sm text-muted-foreground">
                No accounts match the current filter.
              </li>
            )}
          </ul>

          <Pager page={page} total={totalCount} size={PAGE_SIZE} onPage={setPage} />

          {/* Dossier Drawer */}
          <AdminAccountDetailDrawer
            accountId={selectedAccountId}
            open={isDrawerOpen}
            onOpenChange={setIsDrawerOpen}
            onUpdated={() => void refetch()}
          />
        </div>
      )}
    </main>
  );
}

function AccountRow({
  u,
  plans,
  onOpenDossier,
  onRefresh,
}: {
  u: AdminAccountV2Item;
  plans: PlanOption[];
  onOpenDossier: () => void;
  onRefresh: () => void;
}) {
  const [reason, setReason] = useState('');
  const [plan, setPlan] = useState('');
  const [months, setMonths] = useState('12');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const [msg, setMsg] = useState('');
  const [openQuickManage, setOpenQuickManage] = useState(false);

  const sellerMode = u.seller_mode || (u as any).mode;
  const compatiblePlans = useMemo(
    () => plans.filter((p) => !p.target_mode || p.target_mode === sellerMode),
    [plans, sellerMode]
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
      onRefresh();
    }
  };

  const expires = () => {
    const d = new Date();
    d.setMonth(d.getMonth() + Math.max(1, Number(months) || 1));
    return d.toISOString();
  };

  const effectiveExpiresAt = u.expires_at || u.subscription_expires_at;
  const isSubActive =
    Boolean(u.active_subscription_id) &&
    (!effectiveExpiresAt || new Date(effectiveExpiresAt).getTime() > Date.now());

  return (
    <li className="px-4 py-3.5 text-sm hover:bg-muted/10 transition">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 space-y-1">
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={onOpenDossier}
              className="text-left font-bold text-foreground hover:text-primary transition truncate"
            >
              {u.display_name || u.full_name || u.email}
            </button>

            {u.is_admin && (
              <span className="rounded-full bg-primary/15 px-2 py-0.5 text-[10px] font-bold uppercase text-primary">
                Admin
              </span>
            )}

            {u.is_marketer && (
              <span className="rounded-full bg-indigo-500/15 px-2 py-0.5 text-[10px] font-bold uppercase text-indigo-700 dark:text-indigo-400">
                Marketer
              </span>
            )}

            {u.seller_id ? (
              <span className="rounded-full bg-secondary px-2 py-0.5 text-[10px] font-semibold uppercase text-foreground">
                {sellerMode === 'service' ? 'Service Provider' : 'Product Seller'}
              </span>
            ) : (
              <span className="rounded-full bg-muted px-2 py-0.5 text-[10px] font-medium uppercase text-muted-foreground">
                Buyer
              </span>
            )}

            {u.is_verified && (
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
                {(u.storefront_slug || u.store_slug) ? (
                  <Link
                    to="/s/$slug"
                    params={{ slug: (u.storefront_slug || u.store_slug)! }}
                    className="inline-flex items-center gap-1 font-semibold text-primary hover:underline"
                  >
                    {u.storefront_name || u.store_name || u.storefront_slug || u.store_slug}
                    <ExternalLink className="size-3" />
                  </Link>
                ) : (
                  <strong className="text-foreground">{u.storefront_name ?? u.store_name ?? 'No showroom'}</strong>
                )}
              </span>

              <span>
                Status:{' '}
                <strong className={u.seller_status === 'active' ? 'text-emerald-600' : 'text-destructive'}>
                  {u.seller_status}
                </strong>
              </span>

              <span>
                Plan: <strong className="text-foreground">{isSubActive ? (u.plan_name ?? 'Active') : 'Free'}</strong>
                {isSubActive && (u.expires_at || u.subscription_expires_at)
                  ? ` (expires ${fmtDate((u.expires_at || u.subscription_expires_at)!)})`
                  : (u.expires_at || u.subscription_expires_at)
                  ? ' (expired)'
                  : ''}
                {u.cancel_at_period_end && (
                  <span className="text-amber-600 font-bold ml-1">(cancels at period end)</span>
                )}
              </span>
            </div>
          )}
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <Button size="sm" variant="default" onClick={onOpenDossier} className="text-xs font-semibold">
            Dossier & Controls
          </Button>

          {u.seller_id && (
            <Button size="sm" variant="outline" onClick={() => setOpenQuickManage(!openQuickManage)} className="text-xs">
              {openQuickManage ? 'Close' : 'Quick Actions'}
            </Button>
          )}
        </div>
      </div>

      {openQuickManage && u.seller_id && (
        <div className="mt-3 space-y-3 rounded-lg border bg-muted/20 p-3.5">
          <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
            <span className="font-semibold text-muted-foreground">
              Seller Mode: <strong className="uppercase text-foreground">{u.seller_mode}</strong>
            </span>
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
                        p_seller: u.seller_id!,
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
                        p_seller: u.seller_id!,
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
              <option value="">Choose {u.seller_mode === 'service' ? 'service' : 'product'} plan</option>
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
                      p_seller: u.seller_id!,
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
