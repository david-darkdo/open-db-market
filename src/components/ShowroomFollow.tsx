import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from '@tanstack/react-router';
import { UserPlus, Users } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/integrations/supabase/client';
export function ShowroomFollow({ sellerId, isOwner, count }: { sellerId: string; isOwner: boolean; count: number }) {
  const { user } = useAuth(); const qc = useQueryClient(); const [error, setError] = useState(''); const [busy, setBusy] = useState(false); const [showList, setShowList] = useState(false);
  const { data: follows } = useQuery({ queryKey: ['follows', sellerId, user?.id], enabled: !!user, queryFn: async () => {
    const r = await supabase.from('seller_follows').select('user_id,created_at').eq('seller_id', sellerId); if (r.error) throw r.error; return r.data;
  } });
  const following = follows?.some(f => f.user_id === user?.id) ?? false;
  return <div className="mt-4 space-y-2">
    <div className="flex items-center gap-3"><span className="text-sm text-muted-foreground"><Users className="mr-1 inline size-4" />{count} followers</span>
    {isOwner ? <Button variant="ghost" size="sm" onClick={() => setShowList(v => !v)}>View followers</Button> : user ? <Button variant="outline" size="sm" disabled={busy} onClick={async () => {
      setBusy(true); setError(''); const r = following ? await supabase.from('seller_follows').delete().eq('seller_id',sellerId).eq('user_id',user.id) : await supabase.from('seller_follows').insert({ seller_id:sellerId, user_id:user.id });
      if (r.error) setError('Could not update follow.'); else { await qc.invalidateQueries({queryKey:['follows']}); await qc.invalidateQueries({queryKey:['showroom']}); } setBusy(false);
    }}><UserPlus className="size-4" />{following ? 'Unfollow' : 'Follow'}</Button> : <Button asChild size="sm" variant="outline"><Link to="/auth" search={{redirect:'/profile'}}>Sign in to follow</Link></Button>}</div>
    {isOwner && showList && <ul className="divide-y text-sm">{follows?.map(f => <li key={f.user_id} className="py-2">Member {f.user_id.slice(0,8)} · followed {new Date(f.created_at).toLocaleDateString()}</li>)}{!follows?.length && <li className="text-muted-foreground">No followers yet.</li>}</ul>}
    {error && <p role="status" className="text-xs font-medium text-amber-800 dark:text-amber-300">{error}</p>}
  </div>;
}