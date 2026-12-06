import { createFileRoute } from '@tanstack/react-router';
import { Moon, Sun } from 'lucide-react';
import { pageHead } from '@/lib/seo';
import { setTheme, useTheme } from '@/lib/theme';
import { cn } from '@/lib/utils';
import { NotificationPreferencesCard } from '@/components/NotificationPreferencesCard';
import { PushNotificationManager } from '@/components/PushNotificationManager';

export const Route = createFileRoute('/settings')({
  head: () => pageHead('Settings', 'Personalize your visual theme preferences on Zitro Market.', { noindex: true }),
  component: SettingsPage,
});

function SettingsPage() {
  const currentTheme = useTheme();

  return (
    <main className="mx-auto max-w-md px-4 pb-24 pt-8">
      <div className="mb-6">
        <h1 className="font-display text-2xl font-extrabold text-foreground">Settings</h1>
        <p className="mt-1 text-xs text-muted-foreground">Select your visual theme preference for Zitro Market.</p>
      </div>

      <div className="space-y-4">
        <div>
          <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
            Appearance
          </label>
          <div className="mt-3 grid grid-cols-2 gap-3">
            <button
              type="button"
              onClick={() => setTheme('light')}
              aria-pressed={currentTheme === 'light'}
              className={cn(
                'flex flex-col items-center justify-center gap-3 rounded-xl border-2 p-5 text-center transition-all',
                currentTheme === 'light'
                  ? 'border-primary bg-primary/10 text-primary shadow-sm'
                  : 'border-border bg-card text-muted-foreground hover:border-primary/50 hover:text-foreground'
              )}
            >
              <div
                className={cn(
                  'grid size-12 place-items-center rounded-full',
                  currentTheme === 'light' ? 'bg-primary text-primary-foreground' : 'bg-secondary text-muted-foreground'
                )}
              >
                <Sun className="size-6" />
              </div>
              <div>
                <p className="font-display text-sm font-bold text-foreground">Light Mode</p>
                <p className="text-[11px] text-muted-foreground">Clean, bright interface</p>
              </div>
            </button>

            <button
              type="button"
              onClick={() => setTheme('dark')}
              aria-pressed={currentTheme === 'dark'}
              className={cn(
                'flex flex-col items-center justify-center gap-3 rounded-xl border-2 p-5 text-center transition-all',
                currentTheme === 'dark'
                  ? 'border-primary bg-primary/10 text-primary shadow-sm'
                  : 'border-border bg-card text-muted-foreground hover:border-primary/50 hover:text-foreground'
              )}
            >
              <div
                className={cn(
                  'grid size-12 place-items-center rounded-full',
                  currentTheme === 'dark' ? 'bg-primary text-primary-foreground' : 'bg-secondary text-muted-foreground'
                )}
              >
                <Moon className="size-6" />
              </div>
              <div>
                <p className="font-display text-sm font-bold text-foreground">Dark Mode</p>
                <p className="text-[11px] text-muted-foreground">Easy on the eyes</p>
              </div>
            </button>
          </div>
        </div>
      </div>

      <div className="mt-8 space-y-4">
        <PushNotificationManager />
        <NotificationPreferencesCard />
      </div>
    </main>
  );
}
