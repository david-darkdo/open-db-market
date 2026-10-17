import { createFileRoute, Link } from '@tanstack/react-router';
import { queryOptions, useQueryClient, useSuspenseQuery } from '@tanstack/react-query';
import { BadgeCheck, MapPin, Minus, Plus, Trash2, X } from 'lucide-react';
import { useState } from 'react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { getCartFn, setCartQtyFn, removeCartItemFn, clearCartFn } from '@/lib/cart.functions';
import { formatMoney, priceLabel, whatsappLink } from '@/lib/format';
import { pageHead } from '@/lib/seo';

const cartQuery = queryOptions({ queryKey: ['cart'], queryFn: () => getCartFn() });

export const Route = createFileRoute('/cart')({
  head: () => pageHead('My Cart', 'Your Open Markets cart, grouped by seller.', { noindex: true }),
  errorComponent: () => <p role="alert" className="p-10">Your cart could not load.</p>,
  component: CartPage,
});

type CartRow = Awaited<ReturnType<typeof getCartFn>>[number];

function CartPage() {
  const { user, loading } = useAuth();
  if (loading) return <main className="p-10 text-sm text-muted-foreground">Loading…</main>;
  if (!user) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <h1 className="text-2xl font-bold">Your cart</h1>
        <p className="mt-3 text-sm text-muted-foreground">Sign in to see your cart and check out with sellers on WhatsApp.</p>
        <Button asChild className="mt-6"><Link to="/auth" search={{ redirect: '/cart' }}>Sign in</Link></Button>
      </main>
    );
  }
  return <CartBody />;
}

function CartBody() {
  const qc = useQueryClient();
  const { data } = useSuspenseQuery(cartQuery);
  const [busy, setBusy] = useState<string | null>(null);
  const refresh = () => { void qc.invalidateQueries({ queryKey: ['cart'] }); void qc.invalidateQueries({ queryKey: ['cart-count'] }); };

  const groups = new Map<string, { seller: CartRow; items: CartRow[] }>();
  for (const r of data) {
    const key = r.seller_id ?? 'unknown';
    if (!groups.has(key)) groups.set(key, { seller: r, items: [] });
    groups.get(key)!.items.push(r);
  }

  const act = async (id: string, fn: () => Promise<unknown>) => {
    setBusy(id);
    try { await fn(); refresh(); } catch (e) { toast.error(e instanceof Error ? e.message : 'Action failed'); } finally { setBusy(null); }
  };

  return (
    <main className="mx-auto max-w-2xl px-4 pb-24 pt-4">
      <div className="mb-4 flex items-center justify-between">
        <h1 className="font-display text-xl font-extrabold">My Cart ({data.length} item{data.length === 1 ? '' : 's'})</h1>
        {data.length > 0 && (
          <button
            className="flex items-center gap-1 text-xs font-semibold text-muted-foreground hover:text-destructive"
            onClick={() => { if (window.confirm('Remove every item from your cart?')) void act('all', () => clearCartFn()); }}
          >
            <Trash2 className="size-3.5" />Clear Cart
          </button>
        )}
      </div>
      {!data.length && (
        <div className="py-16 text-center">
          <p className="text-sm text-muted-foreground">Your cart is empty.</p>
          <Button asChild variant="outline" className="mt-4"><Link to="/" search={{ category: '' }}>Browse the feed</Link></Button>
        </div>
      )}
      <div className="space-y-5">
        {[...groups.values()].map(({ seller, items }) => {
          const available = items.filter(i => i.status === 'published');
          const subtotal = available.reduce((sum, i) => sum + (Number(i.amount) || 0) * i.quantity, 0);
          const currency = available[0]?.currency_code ?? 'NGN';
          return (
            <section key={seller.seller_id} aria-label={`Cart group for ${seller.seller_name}`} className="rounded-xl border bg-card p-4">
              <header className="mb-3 flex items-center gap-3">
                <span className="grid size-10 shrink-0 place-items-center rounded-full bg-secondary font-display text-sm font-bold text-primary">{seller.seller_name.slice(0, 2).toUpperCase()}</span>
                <div className="min-w-0 flex-1">
                  <p className="flex items-center gap-1 text-sm font-bold">
                    <Link to="/s/$slug" params={{ slug: seller.seller_slug }} className="truncate hover:text-primary">{seller.seller_name}</Link>
                    {seller.seller_verified && <BadgeCheck className="size-4 shrink-0 text-primary" aria-label="Verified seller" />}
                  </p>
                  {seller.city && <p className="flex items-center gap-0.5 text-[11px] text-muted-foreground"><MapPin className="size-3" />{seller.city}</p>}
                </div>
                <span className="shrink-0 text-xs text-muted-foreground">{items.length} item{items.length === 1 ? '' : 's'}</span>
              </header>
              <ul className="divide-y divide-border">
                {items.map(i => (
                  <li key={i.item_id} className="flex items-center gap-3 py-3">
                    <div className="min-w-0 flex-1">
                      <Link to="/p/$slug" params={{ slug: i.slug }} className="block truncate text-sm font-semibold hover:text-primary">{i.title}</Link>
                      <p className="text-xs font-bold text-primary">{priceLabel(i)}{i.status !== 'published' && <span className="ml-2 font-medium text-destructive">No longer available</span>}</p>
                    </div>
                    <div className="flex shrink-0 items-center gap-1 rounded-full border px-1 py-0.5">
                      <button aria-label="Decrease quantity" disabled={busy === i.item_id} onClick={() => void act(i.item_id, () => setCartQtyFn({ data: { itemId: i.item_id, quantity: i.quantity - 1 } }))} className="grid size-6 place-items-center"><Minus className="size-3.5" /></button>
                      <span className="w-6 text-center text-sm font-semibold" aria-live="polite">{i.quantity}</span>
                      <button aria-label="Increase quantity" disabled={busy === i.item_id} onClick={() => void act(i.item_id, () => setCartQtyFn({ data: { itemId: i.item_id, quantity: i.quantity + 1 } }))} className="grid size-6 place-items-center"><Plus className="size-3.5" /></button>
                    </div>
                    <button aria-label={`Remove ${i.title}`} disabled={busy === i.item_id} onClick={() => void act(i.item_id, () => removeCartItemFn({ data: { itemId: i.item_id } }))} className="grid size-7 shrink-0 place-items-center text-muted-foreground hover:text-destructive"><X className="size-4" /></button>
                  </li>
                ))}
              </ul>
              <div className="mt-3 flex items-center justify-between text-sm">
                <span className="font-semibold">Subtotal:</span>
                <span className="font-display text-base font-extrabold">{formatMoney(subtotal, currency)}</span>
              </div>
              <Button
                asChild
                variant="whatsapp"
                className="mt-3 w-full"
              >
                <a
                  target="_blank"
                  rel="noopener noreferrer"
                  href={whatsappLink(seller.whatsapp_e164, seller.seller_name, available.map(i => ({
                    title: i.title,
                    quantity: i.quantity,
                    url: `${typeof window === 'undefined' ? '' : window.location.origin}/p/${i.slug}`,
                    price: priceLabel(i),
                  })))}
                >
                  Chat on WhatsApp with {seller.seller_name}
                </a>
              </Button>
            </section>
          );
        })}
      </div>
    </main>
  );
}
