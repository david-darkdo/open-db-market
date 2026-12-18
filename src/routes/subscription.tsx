import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useEffect } from 'react';
import { ArrowRight, Coins } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/subscription')({
  head: () => pageHead('Zitro Coin Wallet', 'Subscription checkout has been retired in favor of Zitro Coin Wallet.', { noindex: true }),
  component: RetiredSubscriptionHandoffPage,
});

function RetiredSubscriptionHandoffPage() {
  const navigate = useNavigate();

  useEffect(() => {
    void navigate({ to: '/wallet', replace: true });
  }, [navigate]);

  return (
    <main className="mx-auto max-w-lg px-5 py-20 text-center space-y-4">
      <div className="mx-auto grid size-14 place-items-center rounded-full bg-amber-500/10 text-amber-600">
        <Coins className="size-7" />
      </div>
      <h1 className="font-display text-2xl font-extrabold text-foreground">
        Zitro Market Now Runs on Zitro Coins
      </h1>
      <p className="text-sm text-muted-foreground">
        Customer subscription plans and monthly checkout have been retired. Purchase and manage Zitro Coins directly in your Wallet.
      </p>
      <div className="pt-2 flex flex-wrap justify-center gap-3">
        <Button asChild className="font-semibold gap-1.5">
          <Link to="/wallet">
            <span>Open Zitro Coin Wallet</span>
            <ArrowRight className="size-4" />
          </Link>
        </Button>
        <Button asChild variant="outline">
          <Link to="/">Return to Marketplace</Link>
        </Button>
      </div>
    </main>
  );
}
