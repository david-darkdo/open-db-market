import { useEffect, useState } from 'react';
import { Link } from '@tanstack/react-router';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertCircle,
  BadgeCheck,
  CheckCircle2,
  Coins,
  Gift,
  ShieldCheck,
  Sparkles,
  Store,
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
  sendSellerCoinGift,
  type ListingCommentReply,
  type SocialEntityType,
} from '@/lib/social';

const PRESET_AMOUNTS = [10, 25, 50, 100, 250, 500];

export type CoinGiftTarget =
  | {
      mode: 'comment';
      comment: ListingCommentReply;
    }
  | {
      mode: 'seller';
      entityType: SocialEntityType;
      entityId: string;
      slug: string;
      sellerName: string;
      sellerAvatarPath: string | null;
      sellerStorefrontSlug: string | null;
      isVerifiedSeller: boolean;
    };

export function CoinGiftModal({
  open,
  onOpenChange,
  targetComment,
  giftTarget,
  listingTitle,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  targetComment?: ListingCommentReply | null;
  giftTarget?: CoinGiftTarget | null;
  listingTitle: string;
}) {
  const { user } = useAuth();
  const qc = useQueryClient();

  const resolvedTarget: CoinGiftTarget | null =
    giftTarget ?? (targetComment ? { mode: 'comment', comment: targetComment } : null);

  const targetIdentityKey =
    resolvedTarget?.mode === 'seller'
      ? `seller:${resolvedTarget.entityType}:${resolvedTarget.entityId}`
      : resolvedTarget?.mode === 'comment'
        ? `comment:${resolvedTarget.comment.id}`
        : '';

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

  const makeFreshKey = (target: CoinGiftTarget | null): string => {
    if (!target) return '';
    return target.mode === 'seller'
      ? generateGiftIdempotencyKey(target.entityId, 'seller')
      : generateGiftIdempotencyKey(target.comment.id, 'gift');
  };

  useEffect(() => {
    if (open && resolvedTarget) {
      setStep('compose');
      setAmountInput('50');
      setNote('');
      setError('');
      setBusy(false);
      setSentCoins(0);
      setIdempotencyKey(makeFreshKey(resolvedTarget));
    }
  }, [open, targetIdentityKey]);

  if (!resolvedTarget) return null;

  const isSellerMode = resolvedTarget.mode === 'seller';
  const recipientName = isSellerMode
    ? resolvedTarget.sellerName
    : resolvedTarget.comment.author_display_name;
  const recipientAvatarPath = isSellerMode
    ? resolvedTarget.sellerAvatarPath
    : resolvedTarget.comment.author_avatar_path;
  const isSellerBadge = isSellerMode || resolvedTarget.comment.is_listing_seller;
  const isVerifiedBadge = isSellerMode
    ? resolvedTarget.isVerifiedSeller
    : resolvedTarget.comment.is_verified_seller;
  const entityType = isSellerMode
    ? resolvedTarget.entityType
    : resolvedTarget.comment.entity_type;
  const entityId = isSellerMode
    ? resolvedTarget.entityId
    : resolvedTarget.comment.entity_id;

  const parsedAmount = Math.floor(Number(amountInput) || 0);
  const spendable = wallet?.spendable_balance ?? 0;
  const remainingAfterGift = spendable - parsedAmount;
  const insufficient = parsedAmount > 0 && parsedAmount > spendable;
  const avatarSrc = publicMediaUrl(recipientAvatarPath, 'thumb');

  const updateAmount = (nextVal: string) => {
    setAmountInput(nextVal);
    if (error) {
      setError('');
      // Rotate key after an error before starting a new gift attempt
      setIdempotencyKey(makeFreshKey(resolvedTarget));
    }
  };

  const handleContinue = () => {
    setError('');
    if (!Number.isInteger(parsedAmount) || parsedAmount < 1 || parsedAmount > 500) {
      setError('Enter a gift between 1 and 500 Zitro Coins (purchased coins only, same-country limit).');
      return;
    }
    if (insufficient) {
      setError(`Your spendable balance is ${spendable.toLocaleString()} Coins. Top up in Wallet first.`);
      return;
    }
    if (!idempotencyKey) {
      setIdempotencyKey(makeFreshKey(resolvedTarget));
    }
    setStep('confirm');
  };

  const handleConfirmSend = async () => {
    if (busy) return;
    setError('');
    setBusy(true);
    try {
      const key = idempotencyKey || makeFreshKey(resolvedTarget);
      if (!idempotencyKey) setIdempotencyKey(key);

      const res = isSellerMode
        ? await sendSellerCoinGift({
            entityType: resolvedTarget.entityType,
            entityId: resolvedTarget.entityId,
            coinAmount: parsedAmount,
            idempotencyKey: key,
            note: note.trim() || undefined,
          })
        : await sendCommentCoinGift({
            commentId: resolvedTarget.comment.id,
            coinAmount: parsedAmount,
            idempotencyKey: key,
            note: note.trim() || undefined,
          });

      setSentCoins(res.coin_amount);
      setStep('success');
      toast.success(`Sent ${res.coin_amount.toLocaleString()} Zitro Coins to ${recipientName}!`);

      await Promise.all([
        qc.invalidateQueries({ queryKey: ['listing-comments', entityType, entityId] }),
        qc.invalidateQueries({ queryKey: ['listing-conversation-context', entityType] }),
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
            <span>{isSellerMode ? 'Gift Zitro Coins to Seller' : 'Send Zitro Coin Gift'}</span>
          </DialogTitle>
          <DialogDescription className="text-xs">
            {isSellerMode
              ? `Show direct appreciation to ${recipientName} for this listing using your unified Zitro Coin wallet.`
              : `Show appreciation directly to ${recipientName} using your unified Zitro Coin wallet.`}
          </DialogDescription>
        </DialogHeader>

        {/* Recipient Summary Card (Strict Privacy: NEVER exposes recipient's wallet balance) */}
        <div className="rounded-xl border bg-secondary/35 p-3.5 space-y-2">
          <div className="flex items-center gap-2.5">
            <Avatar className="size-9 border">
              {avatarSrc ? <AvatarImage src={avatarSrc} alt={recipientName} /> : null}
              <AvatarFallback className="text-xs font-bold">
                {recipientName.slice(0, 2).toUpperCase()}
              </AvatarFallback>
            </Avatar>
            <div className="min-w-0 flex-1">
              <div className="flex items-center gap-1 min-w-0">
                <p className="truncate text-sm font-bold text-foreground">{recipientName}</p>
                {isVerifiedBadge && (
                  <BadgeCheck className="size-3.5 text-primary shrink-0" aria-label="Verified seller" />
                )}
              </div>
              <p className="truncate text-[11px] text-muted-foreground">On {listingTitle}</p>
            </div>
            {isSellerBadge && (
              <span className="inline-flex items-center gap-1 rounded-full bg-primary/15 px-2 py-0.5 text-[10px] font-bold text-primary shrink-0">
                {isSellerMode && <Store className="size-2.5" />}
                <span>{isSellerMode ? 'Listing Seller' : 'Seller'}</span>
              </span>
            )}
          </div>
          {!isSellerMode && (
            <p className="line-clamp-2 rounded-lg bg-background/70 px-2.5 py-2 text-xs text-muted-foreground italic">
              &ldquo;{resolvedTarget.comment.body}&rdquo;
            </p>
          )}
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
                      onClick={() => updateAmount(String(amt))}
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
                  Or enter a custom amount (1 – 500 purchased Coins · 0 fee)
                </Label>
                <div className="relative mt-1">
                  <Coins className="size-4 text-amber-500 absolute left-3 top-1/2 -translate-y-1/2" />
                  <Input
                    id="custom-gift-coins"
                    type="number"
                    min={1}
                    max={500}
                    step={1}
                    value={amountInput}
                    onChange={(e) => updateAmount(e.target.value)}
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
                placeholder={
                  isSellerMode ? 'Appreciate the quality service and quick responses!' : 'Thank you for the helpful info!'
                }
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
                <span className="font-bold text-foreground">
                  {recipientName}
                  {isSellerMode ? ' (Seller)' : ''}
                </span>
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
              <Button
                type="button"
                variant="outline"
                onClick={() => {
                  setStep('compose');
                  setError('');
                  // Ensure modifying amount/details after going back issues a fresh idempotency key
                  setIdempotencyKey(makeFreshKey(resolvedTarget));
                }}
                disabled={busy}
              >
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
                <strong className="text-foreground">{recipientName}</strong> and recorded in your wallet ledger.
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
