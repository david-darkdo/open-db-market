import { createFileRoute, Link, Outlet } from '@tanstack/react-router';
import { ShieldCheck } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { pageHead } from '@/lib/seo';
import { ADMIN_NAV, useIsAdmin } from '@/lib/admin';

export const Route = createFileRoute('/admin')({
  head: () => pageHead('Command Center', 'Open Markets administration.', { noindex: true }),
  component: AdminLayout,
});

function AdminLayout() {
  const { user, loading } = useAuth();
  const { data: isAdmin, isLoading } = useIsAdmin(user?.id);
  if (loading || (user && isLoading)) return <main className="p-10 text-sm text-muted-foreground">Loading…</main>;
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
        <h1 className="mt-4 text-2xl font-bold">Access denied</h1>
        <p className="mt-3 text-sm text-muted-foreground">This account does not have administrator privileges.</p>
      </main>
    );
  }
  return (
    <div className="mx-auto max-w-6xl px-4 pb-24 pt-4 md:flex md:gap-6">
      <nav aria-label="Command Center" className="-mx-4 mb-4 flex gap-1 overflow-x-auto px-4 md:mx-0 md:w-52 md:shrink-0 md:flex-col md:overflow-visible md:px-0">
        <p className="hidden px-3 pb-2 font-display text-xs font-extrabold uppercase tracking-wider text-primary md:block">Command Center</p>
        {ADMIN_NAV.map(n => (
          <Link key={n.to} to={n.to} activeOptions={{ exact: true }} className="shrink-0 rounded-lg px-3 py-2 text-sm font-semibold text-muted-foreground hover:bg-secondary [&.active]:bg-primary [&.active]:text-primary-foreground">{n.label}</Link>
        ))}
      </nav>
      <div className="min-w-0 flex-1"><Outlet /></div>
    </div>
  );
}

export function AdminHeader({ title, description }: { title: string; description: string }) {
  return <header className="mb-6"><h1 className="font-display text-2xl font-extrabold">{title}</h1><p className="mt-1 text-sm text-muted-foreground">{description}</p></header>;
}
