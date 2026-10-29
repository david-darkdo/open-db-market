import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Building2, Check, Copy, Pencil, Plus, Trash2 } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { AdminHeader, adminSelect } from '@/components/AdminUI';
import { adminDeleteBankAccountFn, adminSaveBankAccountFn } from '@/lib/subscription.functions';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/bank-accounts')({
  head: () => pageHead('Receiving Accounts', 'Manage official payment bank accounts.', { noindex: true }),
  component: BankAccountsPage,
});

type AccountDraft = {
  id?: string;
  bankName: string;
  accountName: string;
  accountNumber: string;
  currencyCode: string;
  countryCode: string;
  instructions: string;
  isActive: boolean;
  sortOrder: number;
};

const emptyAccount: AccountDraft = {
  bankName: '',
  accountName: '',
  accountNumber: '',
  currencyCode: 'NGN',
  countryCode: 'NG',
  instructions: 'Please transfer the exact amount and include your seller showroom name in the transfer description.',
  isActive: true,
  sortOrder: 1,
};

function BankAccountsPage() {
  const qc = useQueryClient();
  const [d, setD] = useState<AccountDraft | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const [msg, setMsg] = useState('');
  const [copiedId, setCopiedId] = useState<string | null>(null);

  const { data: accounts = [] as any[], isLoading } = useQuery<any[]>({
    queryKey: ['admin-receiving-bank-accounts'],
    queryFn: async () => {
      const { data, error } = await (supabase as any).from('receiving_bank_accounts').select('*').order('sort_order');
      if (error) throw error;
      return data ?? [];
    },
  });

  const { data: currencies = [] as any[] } = useQuery<any[]>({
    queryKey: ['currencies'],
    queryFn: async () => (await (supabase as any).from('currencies').select('code,name').order('code')).data ?? [],
  });

  const { data: countries = [] as any[] } = useQuery<any[]>({
    queryKey: ['countries'],
    queryFn: async () => (await (supabase as any).from('countries').select('code,name').order('name')).data ?? [],
  });

  const handleCopy = (num: string, id: string) => {
    void navigator.clipboard.writeText(num);
    setCopiedId(id);
    setTimeout(() => setCopiedId(null), 2000);
  };

  const handleSave = async () => {
    if (!d) return;
    setBusy(true);
    setErr('');
    setMsg('');
    try {
      await adminSaveBankAccountFn({
        data: {
          id: d.id,
          bankName: d.bankName.trim(),
          accountName: d.accountName.trim(),
          accountNumber: d.accountNumber.trim(),
          currencyCode: d.currencyCode,
          countryCode: d.countryCode || null,
          instructions: d.instructions.trim() || null,
          isActive: d.isActive,
          sortOrder: Number(d.sortOrder) || 1,
        },
      });
      setMsg('Bank account details saved successfully. Sellers will see these instructions upon checkout.');
      setD(null);
      void qc.invalidateQueries({ queryKey: ['admin-receiving-bank-accounts'] });
    } catch (e: any) {
      setErr(e?.message ?? 'Failed to save bank account');
    } finally {
      setBusy(false);
    }
  };

  const handleDelete = async (id: string) => {
    if (!confirm('Are you sure you want to delete this receiving bank account?')) return;
    setBusy(true);
    try {
      await adminDeleteBankAccountFn({ data: { id } });
      void qc.invalidateQueries({ queryKey: ['admin-receiving-bank-accounts'] });
    } catch (e: any) {
      alert(e?.message ?? 'Failed to delete account');
    } finally {
      setBusy(false);
    }
  };

  return (
    <main>
      <AdminHeader
        title="Receiving Bank Accounts"
        description="Configure the official receiving bank accounts where sellers transfer subscription fees. Sellers checking out will view these exact details."
      />

      <div className="mb-6 flex justify-between items-center">
        <Button onClick={() => { setD({ ...emptyAccount }); setMsg(''); setErr(''); }}>
          <Plus className="mr-1.5 size-4" /> Add Receiving Account
        </Button>
      </div>

      {msg && <p role="status" className="mb-4 rounded-lg bg-primary/10 p-3 text-sm font-semibold text-primary">{msg}</p>}

      {isLoading ? (
        <p className="text-sm text-muted-foreground">Loading bank accounts…</p>
      ) : accounts.length === 0 ? (
        <div className="rounded-xl border border-dashed p-8 text-center">
          <Building2 className="mx-auto size-10 text-muted-foreground" />
          <h3 className="mt-2 text-base font-bold">No Receiving Accounts Added</h3>
          <p className="mt-1 text-xs text-muted-foreground">Add at least one official account so sellers can pay for subscriptions via bank transfer.</p>
        </div>
      ) : (
        <div className="grid gap-4 sm:grid-cols-2">
          {accounts.map(acc => (
            <div key={acc.id} className="relative rounded-xl border bg-card p-5 transition-colors hover:border-primary">
              <div className="flex items-start justify-between">
                <div>
                  <span className={`rounded px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider ${acc.is_active ? 'bg-primary/10 text-primary' : 'bg-muted text-muted-foreground'}`}>
                    {acc.is_active ? 'Active' : 'Inactive'}
                  </span>
                  <span className="ml-2 rounded bg-secondary px-1.5 py-0.5 text-[10px] font-medium text-muted-foreground">
                    {acc.currency_code} · {acc.country_code ?? 'Global'}
                  </span>
                  <h3 className="mt-2 font-display text-lg font-bold">{acc.bank_name}</h3>
                </div>
                <div className="flex items-center gap-1">
                  <Button
                    variant="ghost"
                    size="sm"
                    className="size-8 p-0"
                    onClick={() => {
                      setD({
                        id: acc.id,
                        bankName: acc.bank_name,
                        accountName: acc.account_name,
                        accountNumber: acc.account_number,
                        currencyCode: acc.currency_code,
                        countryCode: acc.country_code ?? '',
                        instructions: acc.instructions ?? '',
                        isActive: acc.is_active,
                        sortOrder: acc.sort_order ?? 1,
                      });
                    }}
                  >
                    <Pencil className="size-4" />
                  </Button>
                  <Button
                    variant="ghost"
                    size="sm"
                    className="size-8 p-0 text-destructive hover:text-destructive"
                    onClick={() => handleDelete(acc.id)}
                  >
                    <Trash2 className="size-4" />
                  </Button>
                </div>
              </div>

              <div className="mt-3 space-y-1.5 border-t pt-3 text-sm">
                <div>
                  <p className="text-xs text-muted-foreground">Account Name</p>
                  <p className="font-semibold">{acc.account_name}</p>
                </div>
                <div>
                  <p className="text-xs text-muted-foreground">Account Number</p>
                  <div className="flex items-center gap-2">
                    <p className="font-mono text-base font-extrabold tracking-wider text-primary">{acc.account_number}</p>
                    <button
                      type="button"
                      onClick={() => handleCopy(acc.account_number, acc.id)}
                      className="rounded bg-secondary p-1 text-xs hover:text-primary"
                      title="Copy account number"
                    >
                      {copiedId === acc.id ? <Check className="size-3.5 text-primary" /> : <Copy className="size-3.5" />}
                    </button>
                  </div>
                </div>
                {acc.instructions && (
                  <div className="pt-1">
                    <p className="text-xs text-muted-foreground">Instructions</p>
                    <p className="text-xs italic text-muted-foreground">{acc.instructions}</p>
                  </div>
                )}
              </div>
            </div>
          ))}
        </div>
      )}

      {d && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
          <form
            className="w-full max-w-lg space-y-4 rounded-xl border bg-card p-6 shadow-2xl"
            onSubmit={e => {
              e.preventDefault();
              void handleSave();
            }}
          >
            <div className="flex items-center justify-between border-b pb-3">
              <h2 className="font-display text-lg font-bold">
                {d.id ? 'Edit Receiving Account' : 'Add Receiving Account'}
              </h2>
              <Button type="button" variant="ghost" size="sm" onClick={() => setD(null)}>
                Cancel
              </Button>
            </div>

            <div className="grid gap-3 sm:grid-cols-2">
              <div className="sm:col-span-2">
                <Label htmlFor="bank-name">Bank Name</Label>
                <Input
                  id="bank-name"
                  required
                  placeholder="e.g. Zenith Bank, Access Bank"
                  value={d.bankName}
                  onChange={e => setD({ ...d, bankName: e.target.value })}
                />
              </div>

              <div className="sm:col-span-2">
                <Label htmlFor="account-name">Account Name</Label>
                <Input
                  id="account-name"
                  required
                  placeholder="e.g. Zitro Market Global Ltd"
                  value={d.accountName}
                  onChange={e => setD({ ...d, accountName: e.target.value })}
                />
              </div>

              <div className="sm:col-span-2">
                <Label htmlFor="account-number">Account Number</Label>
                <Input
                  id="account-number"
                  required
                  placeholder="e.g. 1012345678"
                  value={d.accountNumber}
                  onChange={e => setD({ ...d, accountNumber: e.target.value })}
                />
              </div>

              <div>
                <Label htmlFor="account-currency">Applicable Currency</Label>
                <select
                  id="account-currency"
                  className={`${adminSelect} w-full`}
                  value={d.currencyCode}
                  onChange={e => setD({ ...d, currencyCode: e.target.value })}
                >
                  {currencies.map(c => (
                    <option key={c.code} value={c.code}>
                      {c.code} — {c.name}
                    </option>
                  ))}
                </select>
              </div>

              <div>
                <Label htmlFor="account-country">Applicable Country</Label>
                <select
                  id="account-country"
                  className={`${adminSelect} w-full`}
                  value={d.countryCode}
                  onChange={e => setD({ ...d, countryCode: e.target.value })}
                >
                  <option value="">Global (All Countries)</option>
                  {countries.map(c => (
                    <option key={c.code} value={c.code}>
                      {c.name} ({c.code})
                    </option>
                  ))}
                </select>
              </div>

              <div className="sm:col-span-2">
                <Label htmlFor="account-instructions">Transfer Instructions for Sellers</Label>
                <textarea
                  id="account-instructions"
                  className="min-h-20 w-full rounded-md border bg-card p-3 text-sm"
                  placeholder="e.g. Please put your showroom name in narration and upload screenshot receipt."
                  value={d.instructions}
                  onChange={e => setD({ ...d, instructions: e.target.value })}
                />
              </div>

              <div className="sm:col-span-2 flex items-center justify-between">
                <label className="flex items-center gap-2 text-sm font-semibold">
                  <input
                    type="checkbox"
                    checked={d.isActive}
                    onChange={e => setD({ ...d, isActive: e.target.checked })}
                  />
                  Active (Displayed to Sellers on Checkout)
                </label>

                <div className="flex items-center gap-2">
                  <Label htmlFor="sort-order" className="text-xs">Sort Order</Label>
                  <Input
                    id="sort-order"
                    type="number"
                    className="w-16"
                    value={d.sortOrder}
                    onChange={e => setD({ ...d, sortOrder: Number(e.target.value) })}
                  />
                </div>
              </div>
            </div>

            {err && <p role="alert" className="text-sm font-semibold text-destructive">{err}</p>}

            <div className="flex justify-end gap-2 pt-2">
              <Button type="button" variant="outline" onClick={() => setD(null)}>
                Cancel
              </Button>
              <Button type="submit" disabled={busy}>
                {busy ? 'Saving…' : 'Save Account'}
              </Button>
            </div>
          </form>
        </div>
      )}
    </main>
  );
}
