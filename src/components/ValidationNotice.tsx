import { AlertCircle } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { cn } from '@/lib/utils';

export type ValidationNoticeAction = {
  label: string;
  onClick: () => void;
};

/**
 * Zitro-branded notice banner using the platform's warm amber/gold + ink accent palette
 * instead of harsh red alerts for incomplete fields, guidance, or retryable hiccups.
 */
export function ValidationNotice({
  title,
  message,
  items,
  action,
  className,
}: {
  title?: string;
  message?: string;
  items?: Array<{ label: string; step?: number; onJump?: () => void }>;
  action?: ValidationNoticeAction;
  className?: string;
}) {
  if (!title && !message && (!items || items.length === 0)) return null;

  return (
    <div
      role="alert"
      className={cn(
        'rounded-xl border border-primary/35 border-l-4 border-l-primary bg-primary/10 px-4 py-3 text-xs text-foreground shadow-xs',
        className,
      )}
    >
      <div className="flex items-start gap-2.5">
        <AlertCircle aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-primary" />
        <div className="min-w-0 flex-1 space-y-1.5">
          {title && <p className="font-display text-sm font-bold text-foreground">{title}</p>}
          {message && <p className="leading-relaxed text-foreground/90">{message}</p>}
          {items && items.length > 0 && (
            <ul className="mt-1.5 space-y-1">
              {items.map((item, idx) => (
                <li key={idx} className="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-background/60 px-2.5 py-1.5">
                  <span className="font-medium text-foreground">{item.label}</span>
                  {item.onJump && (
                    <button
                      type="button"
                      onClick={item.onJump}
                      className="shrink-0 font-bold text-primary underline-offset-2 hover:underline"
                    >
                      Go to step{typeof item.step === 'number' ? ` ${item.step + 1}` : ''} →
                    </button>
                  )}
                </li>
              ))}
            </ul>
          )}
          {action && (
            <div className="pt-1">
              <Button type="button" size="sm" variant="outline" onClick={action.onClick} className="border-primary/40 hover:bg-primary/15">
                {action.label}
              </Button>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
