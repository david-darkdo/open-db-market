import { createFileRoute, Link } from '@tanstack/react-router';
import { useQuery } from '@tanstack/react-query';
import { ShieldCheck } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/integrations/supabase/client';
import { pageHead } from '@/lib/seo';
import { AdminTaxonomy } from '@/components/AdminTaxonomy';

export const Route = createFileRoute('/admin')({
  head: () => pageHead('Command Center', 'Open Markets administration.', { noindex: true }),
  component: AdminPage,
});

function AdminPage() {
  const { user, loading } = useAuth();
  const { data: isAdmin, isLoading } = useQuery({
    queryKey: ['is-admin', user?.id],
    enabled: !!user,
    queryFn: async () => {
      const { data, error } = await supabase.rpc('is_admin');
      if (error) return false;
      return !!data;
    },
  });

  if (loading || isLoading) return <main className="p-10 text-sm text-muted-foreground">Loading…</main>;
  if (!user) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <h1 className="text-2xl font-bold">Command Center</h1>
        <p className="mt-3 text-sm text-muted-foreground">Sign in with an administrator account.</p>
        <Button asChild className="mt-6"><Link to="/auth" search={{ redirect: '/admin' }}>Sign in</Link></Button>
      </main>
    );
  }
  if (!isAdmin) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <ShieldCheck className="mx-auto size-12 text-muted-foreground" />
        <h1 className="mt-4 text-2xl font-bold">No admin access</h1>
        <p className="mt-3 text-sm text-muted-foreground">This account does not have administrator privileges. Admin rights are granted server-side through the roles system.</p>
      </main>
    );
  }
  return <AdminDashboard />;
}

function AdminDashboard() {
  const { data: stats } = useQuery({
    queryKey: ['admin-stats'],
    queryFn: async () => {
      const [sellers, listings, verification] = await Promise.all([
        supabase.from('sellers').select('id', { count: 'exact', head: true }),
        supabase.from('listings').select('id', { count: 'exact', head: true }),
        supabase.from('verification_requests').select('id', { count: 'exact', head: true }).eq('status', 'pending'),
      ]);
      return {
        sellers: sellers.count ?? 0,
        listings: listings.count ?? 0,
        pendingVerification: verification.count ?? 0,
      };
    },
  });
  const card = 'rounded-xl border bg-card p-5';
  return (
    <main className="mx-auto max-w-4xl px-4 pb-24 pt-6">
      <h1 className="mb-1 font-display text-2xl font-extrabold">Command Center</h1>
      <p className="mb-6 text-xs text-muted-foreground">All administrative actions are authorized server-side. This panel is an overview; dedicated management screens are being built out.</p>
      <div className="grid grid-cols-3 gap-3">
        <div className={card}><p className="text-2xl font-extrabold text-primary">{stats?.sellers ?? '…'}</p><p className="text-xs text-muted-foreground">Sellers</p></div>
        <div className={card}><p className="text-2xl font-extrabold text-primary">{stats?.listings ?? '…'}</p><p className="text-xs text-muted-foreground">Listings</p></div>
        <div className={card}><p className="text-2xl font-extrabold text-primary">{stats?.pendingVerification ?? '…'}</p><p className="text-xs text-muted-foreground">Pending verifications</p></div>
      </div>
      <AdminTaxonomy />
      <div className="mt-6 space-y-2 text-sm">
        <p className="rounded-lg border bg-card p-4"><span className="font-semibold">Verification review</span> — server-side <code>review_verification</code> RPC with immutable history is live; the review UI is not built yet.</p>
        <p className="rounded-lg border bg-card p-4"><span className="font-semibold">Plans & entitlements</span> — <code>admin_subscription_change</code> RPC is live; the management UI is not built yet.</p>
        <p className="rounded-lg border bg-card p-4"><span className="font-semibold">Audit history</span> — all privileged changes are written to the audit log by guarded triggers.</p>
      </div>
    </main>
  );
}
