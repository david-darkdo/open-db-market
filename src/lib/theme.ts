import { useSyncExternalStore } from 'react';

export type Theme = 'light' | 'dark';
const KEY = 'om-theme';
let current: Theme = 'dark';
const listeners = new Set<() => void>();

function apply(theme: Theme) {
  current = theme;
  if (typeof document !== 'undefined') document.documentElement.classList.toggle('dark', theme === 'dark');
  listeners.forEach(l => l());
}

export function setTheme(theme: Theme) {
  try { localStorage.setItem(KEY, theme); } catch { /* private mode */ }
  apply(theme);
}

/** Apply the persisted theme once at startup (called from the root route). */
export function initTheme() {
  let stored: Theme = 'dark';
  try { stored = localStorage.getItem(KEY) === 'light' ? 'light' : 'dark'; } catch { /* ignore */ }
  apply(stored);
}

export function useTheme(): Theme {
  return useSyncExternalStore(
    (cb) => { listeners.add(cb); return () => listeners.delete(cb); },
    () => current,
    () => 'dark',
  );
}
