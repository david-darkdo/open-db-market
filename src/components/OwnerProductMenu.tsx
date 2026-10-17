import { useState } from 'react';
import { Link } from '@tanstack/react-router';
import { MoreHorizontal } from 'lucide-react';
import { useQueryClient } from '@tanstack/react-query';
import { Button } from '@/components/ui/button';
import { DropdownMenu, DropdownMenuTrigger, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator } from '@/components/ui/dropdown-menu';
import { supabase } from '@/integrations/supabase/client';
import { parseDbError } from '@/lib/db-errors';

/** Owner-only controls. Ownership is enforced by RLS; this menu only renders for the owner. */
export function OwnerProductMenu({ id, slug }: { id: string; slug: string }) {
  const qc = useQueryClient(); const [error, setError] = useState('');
  const done = () => qc.invalidateQueries({ predicate: q => ['showroom', 'showroom-listings', 'seller-listings', 'public-feed'].includes(String(q.queryKey[0])) });
  const status = async (value: 'draft' | 'archived') => { setError(''); const r = await supabase.from('listings').update({ status: value }).eq('id', id).select('id').single(); if (r.error) setError(parseDbError(r.error).message); else await done(); };
  const remove = async () => {
    if (!confirm('Delete this product permanently? This cannot be undone.')) return;
    setError('');
    const u = await supabase.from('listings').update({ status: 'draft' }).eq('id', id).select('id').single();
    if (u.error) { setError(parseDbError(u.error).message); return; }
    const d = await supabase.from('listings').delete().eq('id', id);
    if (d.error) setError(parseDbError(d.error).message); else await done();
  };
  return <div className="absolute right-1 top-1 z-10">
    <DropdownMenu><DropdownMenuTrigger asChild><Button size="icon" variant="secondary" aria-label="Manage product"><MoreHorizontal className="size-4" /></Button></DropdownMenuTrigger>
      <DropdownMenuContent align="end">
        <DropdownMenuItem asChild><Link to="/sell" search={{ listing: id }}>Edit</Link></DropdownMenuItem>
        <DropdownMenuItem asChild><Link to="/p/$slug" params={{ slug }}>View</Link></DropdownMenuItem>
        <DropdownMenuItem asChild><Link to="/sell" search={{ listing: id }}>Manage media</Link></DropdownMenuItem>
        <DropdownMenuSeparator />
        <DropdownMenuItem onSelect={() => void status('draft')}>Unpublish (save as draft)</DropdownMenuItem>
        <DropdownMenuItem onSelect={() => void status('archived')}>Archive</DropdownMenuItem>
        <DropdownMenuItem className="text-destructive" onSelect={() => void remove()}>Delete</DropdownMenuItem>
      </DropdownMenuContent></DropdownMenu>
    {error && <p role="alert" className="max-w-48 bg-card p-2 text-xs text-destructive">{error}</p>}
  </div>;
}
