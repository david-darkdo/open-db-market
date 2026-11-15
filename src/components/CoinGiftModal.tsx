import { useEffect, useState } from 'react';
import { Link } from '@tanstack/react-router';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertCircle,
  CheckCircle2,
  Coins,
  Gift,
  ShieldCheck,
  Sparkles,
  Wallet,
} from 'lucide-react';
import { toast } from 'sonner';
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar';
import { Button } from '@/components/ui/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Textarea } from '@/components/ui/textarea';
import { useAuth } from '@/lib/auth';
import { fetchWalletSummary } from '@/lib/coins';
import { publicMediaUrl } from '@/lib/format';
import {
  generateGiftIdempotencyKey,
  sendCommentCoinGift,
  type ListingCommentReply,
} from '@/lib/social';

const PRESET_AMOUNTS = [10, 25, 50, 100, 250, 500];

export function CoinGiftModal({
  open,
  onOpenChange,
  targetComment,
  listingTitle,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  targetComment: ListingCommentReply | null;
  listingTitle: string;
}) {
  const { user } = useAuth();
  const qc = useQueryClient();

  const [amountInput, setAmountInput] = useState('50');
  const [note, setNote] = useState('');
  const [step, setStep] = useState<'compose' | 'confirm' | 'success'>('compose');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [idempotencyKey, setIdempotencyKey] = useState('');
  const [sentCoins, setSentCoins] = useState(0);

  const { data: wallet, isLoading: walletLoading } = useQuery({
    queryKey: ['user-wallet', user?.id],
    enabled: !!user?.id && open,
    queryFn: () => fetchWalletSummary(user!.id),
  });

  useEffect(() => {
    if (open && targetComment) {
      setStep('compose');
      setAmountInput('50');
      setNote('');
      setError('');
      setBusy(false);
      setSentCoins(0);
      setIdempotencyKey(generateGiftIdempotencyKey(targetComment.id));
    }
  }, [open, targetComment?.id]);

  if (!targetComment) return null;

  const parsedAmount = Math.floor(Number(amountInput) || 0);
  const spendable = wallet?.spendable_balance ?? 0;
  const remainingAfterGift = spendable - parsedAmount;
  const insufficient = parsedAmount > 0 && parsedAmount > spendable;
  const avatarSrc = publicMediaUrl(targetComment.author_avatar_path, 'thumb');

  const handleContinue = () => {
    setError('');
    if (!Number.isInteger(parsedAmount) || parsedAmount < 1 || parsedAmount > 50000) {
      setError('Enter a gift between 1 and 50,000 Zitro Coins.');
      return;
    }
    if (insufficient) {
      setError(`Your spendable balance is ${spendable.toLocaleString()} Coins. Top up in Wallet first.`);
      return;
    }
    setStep('confirm');
  };

  const handleConfirmSend = async () => {
    if (busy) return;
    setError('');
    setBusy(true);
    try {
      const key = idempotencyKey || generateGiftIdempotencyKey(targetComment.id);
      const res = await sendCommentCoinGift({
        commentId: targetComment.id,
        coinAmount: parsedAmount,
        idempotencyKey: key,
        note: note.trim() || undefined,
      });

      setSentCoins(res.coin_amount);
      setStep('success');
      toast.success(`Sent ${res.coin_amount.toLocaleString()} Zitro Coins to ${targetComment.author_display_name}!`);

      await Promise.all([
        qc.invalidateQueries({ queryKey: ['listing-comments', targetComment.entity_type, targetComment.entity_id] }),
        qc.invalidateQueries({ queryKey: ['user-wallet'] }),
        qc.invalidateQueries({ queryKey: ['user-coin-transactions'] }),
        qc.invalidateQueries({ queryKey: ['notifications-unread'] }),
        qc.invalidateQueries({ queryKey: ['notifications-feed'] }),
      ]);
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Coin gift could not be sent.';
      setError(msg);
      toast.error(msg);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-md rounded-2xl p-5 sm:p-6">
        <DialogHeader>
          <DialogTitle className="flex items-center gap-2 font-display text-lg font-extrabold">
            <span className="grid size-8 place-items-center rounded-full bg-amber-500/15 text-amber-500">
              <Gift className="size-4" />
            </span>
            <span>Send Zitro Coin Gift</span>
          </DialogTitle>
          <DialogDescription className="text-xs">
            Show appreciation directly to {targetComment.author_display_name} using your unified Zitro Coin wallet.
          </DialogDescription>
        </DialogHeader>

        {/* Recipient Summary Card (Strict Privacy: NEVER exposes recipient's balance) */}
        <div className="rounded-xl border bg-secondary/35 p-3.5 space-y-2">
          <div className="flex items-center gap-2.5">
            <Avatar className="size-9 border">
              {avatarSrc ? <AvatarImage src={avatarSrc} alt={targetComment.author_display_name} /> : null}
              <AvatarFallback className="text-xs font-bold">
                {targetComment.author_display_name.slice(0, 2).toUpperCase()}
              </AvatarFallback>
            </Avatar>
            <div className="min-w-0 flex-1">
              <p className="truncate text-sm font-bold text-foreground">
                {targetComment.author_display_name}
              </p>
              <p className="truncate text-[11px] text-muted-foreground">
                On {listingTitle}
              </p>
            </div>
            {targetComment.is_listing_seller && (
              <span className="rounded-full bg-primary/15 px-2 py-0.5 text-[10px] font-bold text-primary">
                Seller
              </span>
            )}
          </div>
          <p className="line-clamp-2 rounded-lg bg-background/70 px-2.5 py-2 text-xs text-muted-foreground italic">
            &ldquo;{targetComment.body}&rdquo;
          </p>
        </div>

        {step === 'compose' && (
          <div className="space-y-4">
            {/* Caller's Own Spendable Balance */}
            <div className="flex items-center justify-between rounded-xl border border-amber-500/20 bg-amber-500/5 px-3.5 py-2.5 text-xs">
              <div className="flex items-center gap-2 text-muted-foreground">
                <Wallet className="size-4 text-amber-500" />
                <span>Your spendable balance</span>
              </div>
              <span className="font-mono font-extrabold text-foreground">
                {walletLoading ? 'Loading…' : `${spendable.toLocaleString()} Coins`}
              </span>
            </div>

            {/* Preset Coin Chips */}
            <div className="space-y-2">
              <Label className="text-xs font-bold">Choose Gift Amount</Label>
              <div className="grid grid-cols-3 gap-2">
                {PRESET_AMOUNTS.map((amt) => {
                  const selected = parsedAmount === amt;
                  return (
                    <button
                      key={amt}
                      type="button"
                      onClick={() => {
                        setAmountInput(String(amt));
                        setError('');
                      }}
                      className={`flex items-center justify-center gap-1 rounded-xl border py-2 text-xs font-extrabold transition ${
                        selected
                          ? 'border-amber-500 bg-amber-500 text-amber-950 shadow-xs'
                          : 'border-border bg-card text-foreground hover:border-amber-500/50 hover:bg-amber-500/5'
                      }`}
                    >
                      <Coins className="size-3.5 shrink-0" />
                      <span>{amt}</span>
                    </button>
                  );
                })}
              </div>

              <div className="pt-1">
                <Label htmlFor="custom-gift-coins" className="text-[11px] text-muted-foreground">
                  Or enter a custom amount (1 – 50,000 Coins)
                </Label>
                <div className="relative mt-1">
                  <Coins className="size-4 text-amber-500 absolute left-3 top-1/2 -translate-y-1/2" />
                  <Input
                    id="custom-gift-coins"
                    type="number"
                    min={1}
                    max={50000}
                    step={1}
                    value={amountInput}
                    onChange={(e) => {
                      setAmountInput(e.target.value);
                      setError('');
                    }}
                    className="pl-9 font-mono font-bold"
                  />
                </div>
              </div>
            </div>

            {/* Optional Note */}
            <div className="space-y-1.5">
              <div className="flex items-center justify-between">
                <Label htmlFor="gift-note" className="text-xs font-bold">
                  Appreciation Note (Optional)
                </Label>
                <span className="text-[10px] text-muted-foreground">{note.length}/200</span>
              </div>
              <Textarea
                id="gift-note"
                value={note}
                maxLength={200}
                rows={2}
                onChange={(e) => setNote(e.target.value)}
                placeholder="Thank you for the helpful info!"
                className="resize-none text-xs"
              />
            </div>

            {insufficient && !walletLoading && (
              <div className="flex items-center justify-between gap-3 rounded-xl border border-amber-500/30 bg-amber-500/10 p-3 text-xs">
                <span className="text-amber-700 dark:text-amber-300 font-medium">
                  Need {(parsedAmount - spendable).toLocaleString()} more Zitro Coins to send this gift.
                </span>
                <Button asChild size="sm" variant="outline" className="shrink-0 h-7 text-xs">
                  <Link to="/wallet" onClick={() => onOpenChange(false)}>
                    Top Up Wallet
                  </Link>
                </Button>
              </div>
            )}

            {error && (
              <div role="alert" className="flex items-start gap-2 rounded-xl border border-destructive/30 bg-destructive/10 p-3 text-xs text-destructive">
                <AlertCircle className="size-4 shrink-0 mt-0.5" />
                <span>{error}</span>
              </div>
            )}

            <DialogFooter className="gap-2 sm:gap-2">
              <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
                Cancel
              </Button>
              <Button
                type="button"
                onClick={handleContinue}
                disabled={walletLoading || parsedAmount < 1 || insufficient}
                className="bg-amber-500 text-amber-950 hover:bg-amber-400 font-bold"
              >
                Review Gift ({parsedAmount > 0 ? parsedAmount.toLocaleString() : 0} Coins)
              </Button>
            </DialogFooter>
          </div>
        )}

        {step === 'confirm' && (
          <div className="space-y-4">
            <div className="rounded-xl border border-amber-500/30 bg-amber-500/5 p-4 space-y-2.5 text-xs">
              <div className="flex items-center justify-between">
                <span className="text-muted-foreground">Recipient</span>
                <span className="font-bold text-foreground">{targetComment.author_display_name}</span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-muted-foreground">Gift Amount</span>
                <span className="font-mono text-base font-black text-amber-500">
                  {parsedAmount.toLocaleString()} Zitro Coins
                </span>
              </div>
              <div className="border-t border-border/60 pt-2 flex items-center justify-between">
                <span className="text-muted-foreground">Remaining Spendable Balance</span>
                <span className="font-mono font-bold text-foreground">
                  {Math.max(0, remainingAfterGift).toLocaleString()} Coins
                </span>
              </div>
              {note.trim() && (
                <div className="border-t border-border/60 pt-2">
                  <span className="text-muted-foreground block mb-1">Note included:</span>
                  <p className="italic text-foreground">&ldquo;{note.trim()}&rdquo;</p>
                </div>
              )}
            </div>

            <div className="flex items-center gap-2 text-[11px] text-muted-foreground">
              <ShieldCheck className="size-4 text-emerald-500 shrink-0" />
              <span>Protected by atomic wallet settlement and duplicate-click protection.</span>
            </div>

            {error && (
              <div role="alert" className="flex items-start gap-2 rounded-xl border border-destructive/30 bg-destructive/10 p-3 text-xs text-destructive">
                <AlertCircle className="size-4 shrink-0 mt-0.5" />
                <span>{error}</span>
              </div>
            )}

            <DialogFooter className="gap-2 sm:gap-2">
              <Button type="button" variant="outline" onClick={() => setStep('compose')} disabled={busy}>
                Back
              </Button>
              <Button
                type="button"
                onClick={() => void handleConfirmSend()}
                disabled={busy}
                className="bg-amber-500 text-amber-950 hover:bg-amber-400 font-bold"
              >
                <Gift className="size-4 mr-1.5" />
                {busy ? 'Sending Coins…' : `Confirm & Send ${parsedAmount.toLocaleString()} Coins`}
              </Button>
            </DialogFooter>
          </div>
        )}

        {step === 'success' && (
          <div className="py-4 text-center space-y-4">
            <div className="mx-auto grid size-14 place-items-center rounded-full bg-emerald-500/15 text-emerald-500 animate-in zoom-in-75 duration-300">
              <CheckCircle2 className="size-8" />
            </div>
            <div>
              <h3 className="font-display text-lg font-extrabold text-foreground flex items-center justify-center gap-1.5">
                <Sparkles className="size-4 text-amber-500" />
                <span>Gift Delivered!</span>
              </h3>
              <p className="mt-1 text-xs text-muted-foreground">
                <strong className="text-foreground">{sentCoins.toLocaleString()} Zitro Coins</strong> were credited to{' '}
                <strong className="text-foreground">{targetComment.author_display_name}</strong> and recorded in your wallet ledger.
              </p>
            </div>
            <div className="flex justify-center gap-2 pt-2">
              <Button asChild variant="outline" size="sm">
                <Link to="/wallet" onClick={() => onOpenChange(false)}>
                  View in Wallet
                </Link>
              </Button>
              <Button size="sm" onClick={() => onOpenChange(false)}>
                Done
              </Button>
            </div>
          </div>
        )}
      </DialogContent>
    </Dialog>
  );
}
