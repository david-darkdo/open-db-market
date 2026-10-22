import { createFileRoute, Link, Navigate } from '@tanstack/react-router';
import { UserRound } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/profile')({
  head: () => pageHead('Profile', 'Your Zitro Market showroom and profile.', { noindex: true }),
  component: ProfilePage,
});

function ProfilePage() {
  const { user, loading } = useAuth();
  const { data: seller, isLoading: sellerLoading, isFetching: sellerFetching } = useMySeller(user?.id);

  if (loading || sellerLoading || (user && sellerFetching)) {
    return <main className="p-10 text-center text-sm text-muted-foreground">Loading profile…</main>;
  }

  if (!user) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <UserRound className="mx-auto size-12 text-muted-foreground" />
        <h1 className="mt-4 text-2xl font-bold">Your Profile</h1>
        <p className="mt-3 text-sm text-muted-foreground">Sign in to view your profile and manage your seller showroom.</p>
        <Button asChild className="mt-6">
          <Link to="/auth" search={{ redirect: '/profile' }}>Sign in</Link>
        </Button>
      </main>
    );
  }

  // If the user has a showroom, navigate directly to it
  if (seller?.store?.slug) {
    return <Navigate to="/s/$slug" params={{ slug: seller.store.slug }} replace />;
  }

  // Otherwise route to seller onboarding to open a showroom
  return <Navigate to="/sell" replace />;
}
