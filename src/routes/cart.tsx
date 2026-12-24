import { createFileRoute, Link } from '@tanstack/react-router';
import { BadgeCheck, MapPin, MessageCircle, Minus, Plus, ShoppingCart, Trash2, X } from 'lucide-react';
import { useState } from 'react';
import { Button } from '@/components/ui/button';
import { PageErrorState, triggerPageReload } from '@/components/PageErrorState';
import { useAuth } from '@/lib/auth';
import { useCartItems, useCartMutations } from '@/lib/cart';
import type { CartItemRow } from '@/lib/cart.functions';
import { formatMoney, priceLabel, publicMediaUrl, whatsappLink } from '@/lib/format';
import { trackWhatsAppInquiry } from '@/lib/telemetry';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/cart')({
  head: () => pageHead('My Cart', 'Your Zitro Market cart, grouped by seller.', { noindex: true }),
  errorComponent: () => (
    <PageErrorState
      title="Your cart could not load."
      message="Check your connection and try again."
      buttonLabel="Reload page"
      secondaryHome
    />
  ),
  component: CartPage,
});

function CartPage() {
  const { user, loading } = useAuth();
  if (loading) {
    return (
      <main className="mx-auto max-w-2xl px-4 pb-24 pt-6">
        <div className="h-7 w-40 animate-pulse rounded bg-secondary" />
        <div className="mt-4 space-y-4">
          <div className="h-44 animate-pulse rounded-xl border bg-card" />
        </div>
      </main>
    );
  }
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
  const { data = [], isLoading, isError, refetch } = useCartItems();
  const { setQuantity, removeItem, clearAll } = useCartMutations();
  const [busy, setBusy] = useState<string | null>(null);

  const groups = new Map<string, { seller: CartItemRow; items: CartItemRow[] }>();
  for (const r of data) {
    const key = r.seller_id ?? 'unknown';
    if (!groups.has(key)) groups.set(key, { seller: r, items: [] });
    groups.get(key)!.items.push(r);
  }

  const act = async (id: string, fn: () => Promise<unknown>) => {
    if (busy === id) return;
    setBusy(id);
    try {
      await fn();
    } finally {
      setBusy(null);
    }
  };

  if (isLoading && !data.length) {
    return (
      <main className="mx-auto max-w-2xl px-4 pb-24 pt-6">
        <div className="h-7 w-40 animate-pulse rounded bg-secondary" />
        <div className="mt-4 space-y-4">
          <div className="h-44 animate-pulse rounded-xl border bg-card" />
        </div>
      </main>
    );
  }

  return (
    <main className="mx-auto max-w-2xl px-4 pb-24 pt-4">
      <div className="mb-4 flex items-center justify-between">
        <h1 className="font-display text-xl font-extrabold">My Cart ({data.length} item{data.length === 1 ? '' : 's'})</h1>
        {data.length > 0 && (
          <button
            type="button"
            disabled={busy === 'all'}
            className="flex items-center gap-1 text-xs font-semibold text-muted-foreground hover:text-destructive disabled:opacity-50"
            onClick={() => { if (window.confirm('Remove every item from your cart?')) void act('all', () => clearAll()); }}
          >
            <Trash2 className="size-3.5" />Clear Cart
          </button>
        )}
      </div>
      {!data.length && (
        isError ? (
          <div className="py-16 text-center">
            <p className="text-sm font-medium text-destructive">We could not load your cart right now.</p>
            <p className="mt-1 text-xs text-muted-foreground">Please check your connection and try again.</p>
            <Button type="button" variant="outline" className="mt-4" onClick={() => triggerPageReload()}>Try again</Button>
          </div>
        ) : (
          <div className="py-16 text-center">
            <p className="text-sm text-muted-foreground">Your cart is empty.</p>
            <Button asChild variant="outline" className="mt-4"><Link to="/" search={{ category: '' }}>Browse the feed</Link></Button>
          </div>
        )
      )}
      <div className="space-y-5">
        {[...groups.values()].map(({ seller, items }) => {
          const available = items.filter(i => i.status === 'published');
          const subtotal = available.reduce((sum, i) => sum + (Number(i.amount) || 0) * i.quantity, 0);
          const currency = available[0]?.currency_code ?? 'NGN';
          const sellerLocation = [seller.city, seller.state].filter(Boolean).join(', ');
          const hasValidWa = /^\+?[1-9]\d{7,14}$/.test((seller.whatsapp_e164 ?? '').replace(/[\s().-]/g, ''));
          return (
            <section key={seller.seller_id} aria-label={`Cart group for ${seller.seller_name}`} className="rounded-xl border bg-card p-4 shadow-card">
              <header className="mb-3 flex items-center gap-3 border-b border-border/60 pb-3">
                <span className="grid size-10 shrink-0 place-items-center rounded-full bg-secondary font-display text-sm font-bold text-primary">{seller.seller_name.slice(0, 2).toUpperCase()}</span>
                <div className="min-w-0 flex-1">
                  <p className="flex items-center gap-1 text-sm font-bold">
                    {seller.seller_slug ? (
                      <Link to="/s/$slug" params={{ slug: seller.seller_slug }} className="truncate hover:text-primary">{seller.seller_name}</Link>
                    ) : (
                      <span className="truncate">{seller.seller_name}</span>
                    )}
                    {seller.seller_verified && <BadgeCheck className="size-4 shrink-0 text-primary" aria-label="Verified seller" />}
                  </p>
                  {sellerLocation && <p className="flex items-center gap-0.5 text-[11px] text-muted-foreground"><MapPin className="size-3" />{sellerLocation}</p>}
                </div>
                <span className="shrink-0 text-xs font-medium text-muted-foreground">{items.length} item{items.length === 1 ? '' : 's'}</span>
              </header>
              <ul className="divide-y divide-border">
                {items.map(i => {
                  const thumb = publicMediaUrl(i.primary_path, 'thumb');
                  const lineTotal = (Number(i.amount) || 0) * i.quantity;
                  return (
                    <li key={i.item_id} className="flex items-center gap-3 py-3">
                      {i.slug ? (
                        <Link to="/p/$slug" params={{ slug: i.slug }} className="grid size-14 shrink-0 place-items-center overflow-hidden rounded-lg border bg-muted">
                          {thumb ? (
                            <img src={thumb} alt={i.title} loading="lazy" decoding="async" className="h-full w-full object-cover" />
                          ) : (
                            <ShoppingCart className="size-5 text-muted-foreground/60" />
                          )}
                        </Link>
                      ) : (
                        <div className="grid size-14 shrink-0 place-items-center overflow-hidden rounded-lg border bg-muted">
                          <ShoppingCart className="size-5 text-muted-foreground/60" />
                        </div>
                      )}
                      <div className="min-w-0 flex-1">
                        {i.slug ? (
                          <Link to="/p/$slug" params={{ slug: i.slug }} className="block truncate text-sm font-semibold hover:text-primary">{i.title}</Link>
                        ) : (
                          <span className="block truncate text-sm font-semibold text-muted-foreground">{i.title}</span>
                        )}
                        <p className="text-xs font-bold text-primary">
                          {priceLabel(i)}
                          {i.quantity > 1 && i.amount !== null && (
                            <span className="ml-1.5 font-normal text-muted-foreground">({formatMoney(lineTotal, i.currency_code)})</span>
                          )}
                          {i.status !== 'published' && <span className="ml-2 font-medium text-destructive">No longer available</span>}
                        </p>
                      </div>
                      <div className="flex shrink-0 items-center gap-1 rounded-full border bg-background px-1 py-0.5">
                        <button
                          type="button"
                          aria-label={`Decrease quantity for ${i.title}`}
                          disabled={busy === i.item_id}
                          onClick={() => void act(i.item_id, () => setQuantity(i.item_id, i.quantity - 1))}
                          className="grid size-7 place-items-center rounded-full hover:bg-secondary disabled:opacity-50"
                        >
                          <Minus className="size-3.5" />
                        </button>
                        <span className="w-6 text-center text-sm font-semibold" aria-live="polite">{i.quantity}</span>
                        <button
                          type="button"
                          aria-label={`Increase quantity for ${i.title}`}
                          disabled={busy === i.item_id || i.quantity >= 99}
                          onClick={() => void act(i.item_id, () => setQuantity(i.item_id, i.quantity + 1))}
                          className="grid size-7 place-items-center rounded-full hover:bg-secondary disabled:opacity-50"
                        >
                          <Plus className="size-3.5" />
                        </button>
                      </div>
                      <button
                        type="button"
                        aria-label={`Remove ${i.title}`}
                        disabled={busy === i.item_id}
                        onClick={() => void act(i.item_id, () => removeItem(i.item_id))}
                        className="grid size-7 shrink-0 place-items-center rounded-full text-muted-foreground hover:bg-destructive/10 hover:text-destructive disabled:opacity-50"
                      >
                        <X className="size-4" />
                      </button>
                    </li>
                  );
                })}
              </ul>
              <div className="mt-3 flex items-center justify-between border-t border-border/60 pt-3 text-sm">
                <span className="font-semibold text-muted-foreground">Vendor subtotal:</span>
                <span className="font-display text-base font-extrabold text-foreground">{formatMoney(subtotal, currency)}</span>
              </div>
              {hasValidWa && available.length > 0 ? (
                <Button
                  asChild
                  variant="whatsapp"
                  className="mt-3 w-full font-bold"
                >
                  <a
                    target="_blank"
                    rel="noopener noreferrer"
                    onClick={(event) => {
                      if (seller.seller_id) {
                        const ref = trackWhatsAppInquiry({
                          entityType: 'cart',
                          entityId: available[0]?.listing_id ?? undefined,
                          sellerId: seller.seller_id,
                          sourceComponent: 'cart_checkout',
                          destinationNumber: seller.whatsapp_e164,
                          metadata: {
                            item_count: available.length,
                            subtotal,
                            currency_code: currency,
                          },
                        });
                        if (ref) {
                          const url = new URL(event.currentTarget.href);
                          url.searchParams.set('text', `${url.searchParams.get('text') ?? ''}\nReference: ${ref}`);
                          event.currentTarget.href = url.toString();
                        }
                      }
                    }}
                    href={whatsappLink(seller.whatsapp_e164, seller.seller_name, available.map(i => ({
                      title: i.title,
                      quantity: i.quantity,
                      url: `${typeof window === 'undefined' ? '' : window.location.origin}/p/${i.slug}`,
                      price: priceLabel(i),
                    })))}
                  >
                    <MessageCircle className="size-4" />
                    Check out on WhatsApp
                  </a>
                </Button>
              ) : (
                <Button variant="whatsapp" disabled className="mt-3 w-full opacity-60">
                  <MessageCircle className="size-4" />
                  {available.length === 0 ? 'No available items to check out' : 'Seller WhatsApp unavailable'}
                </Button>
              )}
            </section>
          );
        })}
      </div>
    </main>
  );
}
