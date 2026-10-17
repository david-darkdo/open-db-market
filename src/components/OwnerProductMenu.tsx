import { useState } from 'react';
import { Link } from '@tanstack/react-router';
import { MoreHorizontal } from 'lucide-react';
import { useQueryClient } from '@tanstack/react-query';
import { Button } from '@/components/ui/button';
import { DropdownMenu, DropdownMenuTrigger, DropdownMenuContent, DropdownMenuItem } from '@/components/ui/dropdown-menu';
import { supabase } from '@/integrations/supabase/client';
import { parseDbError } from '@/lib/db-errors';
export function OwnerProductMenu({ id, slug }: { id: string; slug: string }) {
  const qc = useQueryClient(); const [error, setError] = useState('');
  const status = async (value: 'draft' | 'archived') => { setError(''); const r = await supabase.from('listings').update({ status: value }).eq('id', id).select('id').single(); if (r.error) setError(parseDbError(r.error).message); else await qc.invalidateQueries(); };
  return <div className="absolute right-1 top-1 z-10">
    <DropdownMenu><DropdownMenuTrigger asChild><Button size="icon" variant="secondary" aria-label="Manage product"><MoreHorizontal className="size-4" /></Button></DropdownMenuTrigger><DropdownMenuContent align="end"><DropdownMenuItem asChild><Link to="/sell" search={{ listing: id }}>Edit Product</Link></DropdownMenuItem><DropdownMenuItem asChild><Link to="/p/$slug" params={{ slug }}>View Product</Link></DropdownMenuItem><DropdownMenuItem onSelect={() => void status('draft')}>Unpublish</DropdownMenuItem><DropdownMenuItem onSelect={() => void status('archived')}>Archive</DropdownMenuItem></DropdownMenuContent></DropdownMenu>
    {error && <p role="alert" className="max-w-48 bg-card p-2 text-xs text-destructive">{error}</p>}
  </div>;
}