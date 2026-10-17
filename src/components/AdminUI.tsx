import { Button } from '@/components/ui/button';

export function AdminHeader({ title, description }: { title: string; description: string }) {
  return <header className="mb-6"><h1 className="font-display text-2xl font-extrabold">{title}</h1><p className="mt-1 text-sm text-muted-foreground">{description}</p></header>;
}

export function Stat({ label, value }: { label: string; value: number | string | undefined }) {
  return <div className="rounded-xl border bg-card p-4"><p className="text-2xl font-extrabold text-primary">{value ?? '…'}</p><p className="text-xs text-muted-foreground">{label}</p></div>;
}

export function Pager({ page, total, size, onPage }: { page: number; total: number; size: number; onPage: (p: number) => void }) {
  const pages = Math.max(1, Math.ceil(total / size));
  return (
    <div className="mt-4 flex items-center justify-between text-sm text-muted-foreground">
      <span>{total} result{total === 1 ? '' : 's'} · page {page + 1} of {pages}</span>
      <div className="flex gap-2">
        <Button size="sm" variant="outline" disabled={page === 0} onClick={() => onPage(page - 1)}>Previous</Button>
        <Button size="sm" variant="outline" disabled={page + 1 >= pages} onClick={() => onPage(page + 1)}>Next</Button>
      </div>
    </div>
  );
}

export const adminSelect = 'h-10 rounded-md border bg-card px-3 text-sm';
