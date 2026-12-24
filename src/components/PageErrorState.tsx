import { useState } from 'react';
import { Link } from '@tanstack/react-router';
import { Loader2, RefreshCw } from 'lucide-react';

export function triggerPageReload() {
  if (typeof window !== 'undefined') {
    window.location.reload();
  }
}

export function PageErrorState({
  title = "This page didn't load",
  message = 'Check your connection and try again.',
  buttonLabel = 'Try again',
  secondaryHome = false,
  hardHomeLink = false,
  onReload,
  className = '',
}: {
  title?: string;
  message?: string;
  buttonLabel?: string;
  secondaryHome?: boolean;
  hardHomeLink?: boolean;
  onReload?: () => void;
  className?: string;
}) {
  const [reloading, setReloading] = useState(false);

  const handleClick = () => {
    if (reloading) return;
    setReloading(true);
    if (typeof window !== 'undefined') {
      window.setTimeout(() => setReloading(false), 4000);
    }
    if (onReload) {
      onReload();
      return;
    }
    triggerPageReload();
  };

  return (
    <main className={`mx-auto max-w-6xl px-4 py-16 text-center ${className}`.trim()}>
      <p role="alert" className="text-base font-semibold text-foreground">
        {title}
      </p>
      {message && <p className="mt-1 text-sm text-muted-foreground">{message}</p>}
      <div className="mt-4 flex flex-wrap items-center justify-center gap-2">
        <button
          type="button"
          disabled={reloading}
          onClick={handleClick}
          className="inline-flex items-center justify-center gap-1.5 rounded-md bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90 disabled:opacity-70"
        >
          {reloading ? <Loader2 className="size-4 animate-spin" /> : <RefreshCw className="size-4" />}
          <span>{reloading ? 'Reloading…' : buttonLabel}</span>
        </button>
        {secondaryHome && (
          hardHomeLink ? (
            <a
              href="/"
              className="inline-flex items-center justify-center rounded-md border border-input bg-background px-4 py-2 text-sm font-medium text-foreground transition-colors hover:bg-accent"
            >
              Go home
            </a>
          ) : (
            <Link
              to="/"
              search={{ category: '' }}
              className="inline-flex items-center justify-center rounded-md border border-input bg-background px-4 py-2 text-sm font-medium text-foreground transition-colors hover:bg-accent"
            >
              Go home
            </Link>
          )
        )}
      </div>
    </main>
  );
}
