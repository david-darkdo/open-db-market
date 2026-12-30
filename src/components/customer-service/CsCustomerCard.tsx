import {
  AlertTriangle,
  CheckCircle2,
  Coins,
  ExternalLink,
  Lock,
  MessageCircle,
  Phone,
  ShieldAlert,
  Sparkles,
  Store,
  User,
} from 'lucide-react';
import {
  ATTENTION_META,
  CS_TEMPLATES,
  formatAttentionTiming,
  friendlyCsError,
  logCsContactLaunch,
  telUrl,
  whatsappChatUrl,
  type CsStageDirectoryItem,
} from '@/lib/customer-service';
import { toast } from 'sonner';

interface CsCustomerCardProps {
  item: CsStageDirectoryItem;
  csDisplayName?: string | null;
  onSelect: (userId: string) => void;
  onLaunchLogged?: () => void;
}

export function CsCustomerCard({
  item,
  csDisplayName,
  onSelect,
  onLaunchLogged,
}: CsCustomerCardProps) {
  const attMeta = ATTENTION_META[item.attention_state] ?? ATTENTION_META.on_track;
  const timingLabel = formatAttentionTiming(item.attention_state, item.attention_due_at);
  const template = CS_TEMPLATES[item.lifecycle_stage] ?? CS_TEMPLATES.business_setup;
  const waHref = whatsappChatUrl(
    item.phone,
    template.buildMessage(item, csDisplayName || 'Customer Service'),
  );
  const callHref = telUrl(item.phone);

  const optOutBlocked = Boolean(item.customer_opted_out || item.do_not_contact);
  const auth = item.my_active_authorisation ?? null;
  const doNotTouchLocked = Boolean(item.is_protected);
  const canLaunchChannel = (ch: 'whatsapp_chat' | 'phone_call') => {
    if (optOutBlocked) return false;
    if (!doNotTouchLocked) return true;
    return Boolean(auth && auth.status === 'active' && auth.allowed_channels.includes(ch));
  };

  const handleQuickLaunch = async (
    e: React.MouseEvent,
    channel: 'whatsapp_chat' | 'phone_call',
    href: string | null,
  ) => {
    e.stopPropagation();
    if (!href) {
      toast.error('No valid phone number on file for this customer.');
      return;
    }
    if (optOutBlocked) {
      toast.error('Outreach disabled: customer opted out (Do Not Contact).');
      return;
    }
    if (!canLaunchChannel(channel)) {
      toast.error('Account marked Do Not Touch by Founder. Outreach requires explicit Contact Authorisation.');
      return;
    }
    try {
      await logCsContactLaunch(item.user_id, channel);
      onLaunchLogged?.();
    } catch (err) {
      toast.error(friendlyCsError(err));
      return;
    }
    window.open(href, '_blank', 'noopener,noreferrer');
  };

  return (
    <article
      onClick={() => onSelect(item.user_id)}
      className="group cursor-pointer rounded-2xl border border-border/80 bg-card p-3.5 shadow-2xs transition hover:border-primary/50 hover:shadow-sm"
    >
      <div className="flex items-start justify-between gap-2.5">
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-1.5">
            {item.attention_is_unread && (
              <span
                title="Unread update"
                className="inline-block size-2 shrink-0 rounded-full bg-primary ring-2 ring-primary/30"
              />
            )}
            <h3 className="truncate text-sm font-bold text-foreground group-hover:text-primary">
              {item.store_name || item.display_name}
            </h3>
            <span className="inline-flex items-center gap-1 rounded-full border border-border/70 bg-secondary/70 px-2 py-0.5 text-[10px] font-semibold text-muted-foreground">
              {item.subject_kind === 'service_provider' ? (
                <Sparkles className="size-2.5 text-amber-400" />
              ) : item.subject_kind === 'customer' ? (
                <User className="size-2.5 text-sky-400" />
              ) : (
                <Store className="size-2.5 text-primary" />
              )}
              <span>
                {item.subject_kind === 'service_provider'
                  ? 'Service'
                  : item.subject_kind === 'customer'
                    ? 'Customer'
                    : 'Merchant'}
              </span>
            </span>
            {item.is_protected && (
              <span className="inline-flex items-center gap-0.5 rounded-full border border-rose-500/40 bg-rose-500/15 px-1.5 py-0.5 text-[10px] font-bold text-rose-300">
                <Lock className="size-2.5" /> Do Not Touch
              </span>
            )}
            {item.is_protected && auth && (
              <span className="inline-flex items-center gap-0.5 rounded-full border border-emerald-500/40 bg-emerald-500/15 px-1.5 py-0.5 text-[10px] font-bold text-emerald-300">
                <ShieldAlert className="size-2.5" /> {auth.status === 'launched' ? 'Log Outcome' : 'Authorised'}
              </span>
            )}
          </div>

          <p className="mt-0.5 truncate text-xs text-muted-foreground">
            {item.store_name && item.display_name !== item.store_name ? `${item.display_name} • ` : ''}
            {item.location_label || item.country_code || 'Location pending'}
            {item.niche_name ? ` • ${item.niche_name}` : ''}
          </p>
        </div>

        <div className="flex shrink-0 flex-col items-end gap-1">
          <span
            className={`inline-flex items-center rounded-full border px-2 py-0.5 text-[10px] font-bold ${attMeta.badgeClass}`}
          >
            {attMeta.label}
          </span>
          <span className="text-[10px] font-medium text-muted-foreground">{timingLabel}</span>
        </div>
      </div>

      {/* Stage Group & Operational Snapshot */}
      <div className="mt-2.5 flex flex-wrap items-center gap-1.5 text-[11px]">
        <span className="rounded-full bg-secondary px-2.5 py-0.5 font-semibold text-foreground">
          {item.stage_group_label}
        </span>

        {item.subject_kind !== 'customer' && (
          <>
            <span className="rounded-full border border-border/60 bg-background/60 px-2 py-0.5 text-muted-foreground">
              {item.active_count} active
              {item.sleeping_count > 0 ? ` • ${item.sleeping_count} sleeping` : ''}
            </span>
            <span className="inline-flex items-center gap-1 rounded-full border border-border/60 bg-background/60 px-2 py-0.5 text-muted-foreground">
              <Coins className="size-3 text-amber-400" />
              {item.wallet_spendable}c{item.has_active_promo ? ' • Promo On' : ''}
            </span>
          </>
        )}

        {item.total_req_count > 0 && (
          <span className="inline-flex items-center gap-1 rounded-full border border-border/60 bg-background/60 px-2 py-0.5 text-muted-foreground">
            <CheckCircle2 className="size-3 text-emerald-400" />
            {item.completed_count}/{item.total_req_count}
          </span>
        )}
      </div>

      {/* Why here / Blocker / Next step */}
      <div className="mt-2 rounded-xl bg-secondary/45 px-2.5 py-2 text-xs">
        <p className="line-clamp-1 font-medium text-foreground">
          {(item.customer_blocker || item.zitro_blocker) && (
            <AlertTriangle className="mr-1 inline size-3 text-amber-400" />
          )}
          {item.stage_reason || item.next_recommended_action}
        </p>
        {item.next_recommended_action && (
          <p className="mt-0.5 line-clamp-1 text-[11px] text-muted-foreground">
            Next: {item.next_recommended_action}
          </p>
        )}
      </div>

      {/* Footer: contact state + direct logged actions */}
      <div className="mt-2.5 flex flex-wrap items-center justify-between gap-2 pt-0.5">
        <div className="text-[11px] text-muted-foreground">
          {item.last_contact_at ? (
            <span>
              Last touch {new Date(item.last_contact_at).toLocaleDateString()} ({item.last_contact_outcome || 'logged'})
            </span>
          ) : (
            <span>No direct outreach yet</span>
          )}
        </div>

        <div className="flex items-center gap-1.5">
          {item.store_slug && (
            <a
              href={`/s/${item.store_slug}`}
              target="_blank"
              rel="noreferrer"
              onClick={(e) => e.stopPropagation()}
              className="inline-flex items-center gap-1 rounded-full border border-border px-2.5 py-1 text-[11px] font-semibold text-muted-foreground hover:bg-secondary hover:text-foreground"
            >
              <ExternalLink className="size-3" /> Showroom
            </a>
          )}
          {doNotTouchLocked && !canLaunchChannel('phone_call') && !canLaunchChannel('whatsapp_chat') && (
            <span className="inline-flex items-center gap-1 rounded-full border border-rose-500/30 bg-rose-500/10 px-2.5 py-1 text-[10px] font-bold text-rose-300">
              <Lock className="size-2.5" /> {auth?.status === 'launched' ? 'Open Profile to Log' : 'Outreach Locked'}
            </span>
          )}
          {callHref && canLaunchChannel('phone_call') && (
            <button
              type="button"
              onClick={(e) => handleQuickLaunch(e, 'phone_call', callHref)}
              className="inline-flex items-center gap-1 rounded-full border border-border px-2.5 py-1 text-[11px] font-semibold text-foreground hover:bg-secondary"
            >
              <Phone className="size-3" /> Call
            </button>
          )}
          {waHref && canLaunchChannel('whatsapp_chat') && (
            <button
              type="button"
              onClick={(e) => handleQuickLaunch(e, 'whatsapp_chat', waHref)}
              className="inline-flex items-center gap-1 rounded-full bg-emerald-600/90 px-2.5 py-1 text-[11px] font-semibold text-white hover:bg-emerald-600"
            >
              <MessageCircle className="size-3" /> WhatsApp
            </button>
          )}
        </div>
      </div>
    </article>
  );
}
