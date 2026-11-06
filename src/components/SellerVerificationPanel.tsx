import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { AlertCircle, BadgeCheck, Clock, ShieldAlert, ShieldCheck } from 'lucide-react';
import { toast } from 'sonner';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import { Label } from '@/components/ui/label';

interface VerificationRequestRow {
  id: string;
  evidence: {
    business_type?: string | null;
    registration_no?: string | null;
    notes?: string | null;
  } | null;
  status: string;
  workflow_state: string;
  review_note: string | null;
  created_at: string;
  reviewed_at: string | null;
}

function formatVerificationStateLabel(state: string | undefined, isVerified: boolean): {
  label: string;
  tone: 'approved' | 'pending' | 'resubmit' | 'rejected' | 'not_submitted';
} {
  if (isVerified || state === 'approved') {
    return { label: 'Approved', tone: 'approved' };
  }
  if (!state) {
    return { label: 'Not submitted', tone: 'not_submitted' };
  }
  if (state === 'pending') {
    return { label: 'Pending review', tone: 'pending' };
  }
  if (state === 'changes_requested') {
    return { label: 'Requires resubmission', tone: 'resubmit' };
  }
  if (state === 'rejected' || state === 'revoked') {
    return { label: 'Rejected', tone: 'rejected' };
  }
  return { label: state, tone: 'pending' };
}

export function SellerVerificationPanel({
  sellerId,
  isVerified,
}: {
  sellerId: string;
  isVerified: boolean;
}) {
  const qc = useQueryClient();
  const [businessType, setBusinessType] = useState('Registered Business / CAC');
  const [registrationNo, setRegistrationNo] = useState('');
  const [notes, setNotes] = useState('');
  const [submitting, setSubmitting] = useState(false);

  const { data: requests = [], isLoading } = useQuery({
    queryKey: ['seller-verification-requests', sellerId],
    queryFn: async (): Promise<VerificationRequestRow[]> => {
      const { data, error } = await supabase
        .from('verification_requests')
        .select('id,evidence,status,workflow_state,review_note,created_at,reviewed_at')
        .eq('seller_id', sellerId)
        .order('created_at', { ascending: false });
      if (error) throw error;
      return (data ?? []) as unknown as VerificationRequestRow[];
    },
  });

  const latest = requests[0];
  const hasPending = requests.some((r) => r.workflow_state === 'pending');
  const statusDisplay = formatVerificationStateLabel(latest?.workflow_state, isVerified);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!businessType.trim()) {
      toast.error('Please enter your business type.');
      return;
    }
    setSubmitting(true);
    try {
      const { error } = await (supabase.from('verification_requests') as any).insert({
        seller_id: sellerId,
        evidence: {
          business_type: businessType.trim(),
          registration_no: registrationNo.trim() || null,
          notes: notes.trim() || null,
        },
        workflow_state: 'pending',
      });
      if (error) throw error;
      toast.success('Verification request submitted for administrative review.');
      setRegistrationNo('');
      setNotes('');
      await qc.invalidateQueries({ queryKey: ['seller-verification-requests', sellerId] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not submit verification request');
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <section aria-label="Business Verification" className="space-y-5">
      <div className="rounded-2xl border bg-card p-5 shadow-2xs">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="flex items-start gap-3">
            {isVerified ? (
              <div className="grid size-10 shrink-0 place-items-center rounded-full bg-primary/15 text-primary">
                <BadgeCheck className="size-6" />
              </div>
            ) : (
              <div className="grid size-10 shrink-0 place-items-center rounded-full bg-secondary text-muted-foreground">
                <ShieldCheck className="size-5" />
              </div>
            )}
            <div>
              <div className="flex flex-wrap items-center gap-2">
                <h2 className="font-display text-xl font-extrabold">
                  {isVerified ? 'Verified Business Account' : 'Business Verification'}
                </h2>
                <span
                  className={`inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-xs font-semibold ${
                    statusDisplay.tone === 'approved'
                      ? 'bg-emerald-500/15 text-emerald-700'
                      : statusDisplay.tone === 'rejected'
                        ? 'bg-destructive/15 text-destructive'
                        : statusDisplay.tone === 'resubmit'
                          ? 'bg-amber-500/20 text-amber-800'
                          : statusDisplay.tone === 'pending'
                            ? 'bg-amber-500/15 text-amber-700'
                            : 'bg-secondary text-muted-foreground'
                  }`}
                >
                  {statusDisplay.tone === 'pending' && <Clock className="size-3" />}
                  {statusDisplay.tone === 'approved' && <BadgeCheck className="size-3" />}
                  {statusDisplay.tone === 'resubmit' && <AlertCircle className="size-3" />}
                  {statusDisplay.tone === 'rejected' && <ShieldAlert className="size-3" />}
                  <span>{statusDisplay.label}</span>
                </span>
              </div>
              <p className="mt-1 text-xs leading-relaxed text-muted-foreground">
                {isVerified
                  ? 'Your business is verified on Zitro Market. The Verified Business badge is active on your public showroom and listings.'
                  : 'Verified status is granted only after Zitro Market administrators review your submitted business details. Unverified or pending accounts never display a public Verified badge.'}
              </p>
            </div>
          </div>
        </div>

        {/* Latest Request Status */}
        {!isLoading && latest && (
          <div className="mt-4 rounded-xl border bg-muted/30 p-4 text-xs">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <span className="font-bold uppercase tracking-wider text-muted-foreground">
                Latest Submission ({new Date(latest.created_at).toLocaleDateString()})
              </span>
              <span className="font-semibold text-foreground">{statusDisplay.label}</span>
            </div>
            {latest.evidence?.business_type && (
              <p className="mt-2 font-medium text-foreground">
                Structure: {latest.evidence.business_type}{' '}
                {latest.evidence.registration_no ? `· Registration ID: ${latest.evidence.registration_no}` : ''}
              </p>
            )}
            {latest.evidence?.notes && (
              <p className="mt-1 text-muted-foreground">Submitted details: {latest.evidence.notes}</p>
            )}
            {latest.review_note && (
              <div className="mt-2 rounded-lg border bg-card p-2.5 font-medium text-foreground">
                <span className="text-[11px] font-bold uppercase text-muted-foreground">Administrator Review Note: </span>
                <span>{latest.review_note}</span>
              </div>
            )}
          </div>
        )}

        {/* Request Form if not verified and no pending request */}
        {!isVerified && !hasPending && (
          <form onSubmit={handleSubmit} className="mt-5 space-y-4 border-t pt-5">
            <h3 className="font-display text-sm font-bold">
              {latest?.workflow_state === 'changes_requested'
                ? 'Update & Resubmit Business Verification'
                : latest?.workflow_state === 'rejected'
                  ? 'Submit New Verification Application'
                  : 'Request Business Verification'}
            </h3>
            <div className="grid gap-4 sm:grid-cols-2">
              <div className="space-y-1.5">
                <Label htmlFor="ver-business-type">Business Category / Structure</Label>
                <Input
                  id="ver-business-type"
                  value={businessType}
                  onChange={(e) => setBusinessType(e.target.value)}
                  placeholder="e.g. Registered Company (CAC), Trade Showroom, Artisan Workshop"
                  required
                />
              </div>
              <div className="space-y-1.5">
                <Label htmlFor="ver-reg-no">Registration Number (CAC / Trade ID, optional)</Label>
                <Input
                  id="ver-reg-no"
                  value={registrationNo}
                  onChange={(e) => setRegistrationNo(e.target.value)}
                  placeholder="e.g. RC-1234567 or BN-987654"
                />
              </div>
            </div>
            <div className="space-y-1.5">
              <Label htmlFor="ver-notes">Physical Address, Trade References, or Verification Notes</Label>
              <Textarea
                id="ver-notes"
                rows={3}
                value={notes}
                onChange={(e) => setNotes(e.target.value)}
                placeholder="Provide your showroom address, market association details, or links to help our team verify your business..."
              />
            </div>
            <Button type="submit" disabled={submitting}>
              {submitting
                ? 'Submitting…'
                : latest?.workflow_state === 'changes_requested'
                  ? 'Resubmit for Review'
                  : 'Submit Verification Request'}
            </Button>
          </form>
        )}
      </div>
    </section>
  );
}
