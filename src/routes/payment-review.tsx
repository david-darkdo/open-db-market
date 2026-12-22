import { createFileRoute } from '@tanstack/react-router';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { pageHead } from '@/lib/seo';
import { supabase } from '@/integrations/supabase/client';

export const Route = createFileRoute('/payment-review')({
  head: () => pageHead('Payment Review', 'Second review of large payments.', { noindex: true }),
  component: PaymentReviewPage,
});

const db = supabase as any;

function PaymentReviewPage() {
  const { user, loading } = useAuth();
  const qc = useQueryClient();
  const [notes, setNotes] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState('');
  const [message, setMessage] = useState('');
  const { data, isLoading, error } = useQuery({
    queryKey: ['second-review-orders', user?.id],
    enabled: !!user?.id,
    queryFn: async () => {
      const res = await db.rpc('admin_list_coin_purchase_orders', { p_status: 'awaiting_second_review' });
      if (res.error) throw res.error;
      return (res.data ?? []) as any[];
    },
    refetchInterval: 30_000,
  });

  const confirm = async (id: string) => {
    setBusy(id);
    setMessage('');
    const res = await db.rpc('confirm_second_review_purchase_order', { p_order_id: id, p_notes: notes[id] ?? '' });
    setBusy('');
    setMessage(res.error ? res.error.message : 'Payment confirmed and coins credited.');
    await qc.invalidateQueries({ queryKey: ['second-review-orders'] });
  };

  if (loading || (user && isLoading)) return <main className="p-10 text-sm">Loading…</main>;
  if (!user) return <main className="p-10 text-sm">Sign in to review payments.</main>;
  if (error) return <main className="p-10 text-sm">Could not load payment review: {(error as Error).message}</main>;

  return (
    <main className="mx-auto max-w-xl space-y-3 px-4 pb-24 pt-4">
      <h1 className="text-xl font-bold">Payment Review</h1>
      <p className="text-xs text-muted-foreground">Check the bank account yourself before confirming.</p>
      {message && <p role="status" className="rounded-lg border p-3 text-sm">{message}</p>}
      {!data?.length && <p className="text-sm text-muted-foreground">No payments are waiting.</p>}
      {data?.map((o) => (
        <section key={o.id} className="space-y-2 rounded-xl border bg-card p-4 text-sm">
          <p className="font-bold">{o.currency_code ?? 'NGN'} {Number(o.verified_amount ?? o.price_amount).toLocaleString()}</p>
          <p>{o.payment_reference}</p>
          <p>{o.profiles?.display_name} · {o.profiles?.email}</p>
          <p>Bank reference: {o.bank_settlement_reference || 'not recorded'}</p>
          <p>Customer narration: {o.customer_narration || 'none'}</p>
          <p>First review: {o.first_review_notes || 'no notes'}</p>
          {o.first_reviewed_by === user.id ? (
            <p className="text-muted-foreground">You did the first review, so another reviewer must confirm.</p>
          ) : (
            <>
              <textarea
                aria-label="Review notes"
                placeholder="What did you check? (at least 5 characters)"
                className="w-full rounded-lg border bg-background p-2"
                value={notes[o.id] ?? ''}
                onChange={(e) => setNotes((n) => ({ ...n, [o.id]: e.target.value }))}
              />
              <Button disabled={!!busy || (notes[o.id] ?? '').trim().length < 5} onClick={() => void confirm(o.id)}>
                {busy === o.id ? 'Confirming…' : 'Confirm payment'}
              </Button>
            </>
          )}
        </section>
      ))}
    </main>
  );
}
