import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Heart } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/integrations/supabase/client';

/**
 * Product like control.
 * Shows aggregate like count only; individual member identities are never exposed.
 */
export function ProductLike({ listingId }: { listingId: string; isOwner?: boolean }) {
  const { user } = useAuth();
  const qc = useQueryClient();
  const [error, setError] = useState('');

  const { data } = useQuery({
    queryKey: ['product-likes', listingId, user?.id],
    queryFn: async () => {
      const count = await supabase.rpc('product_like_count', { p_listing: listingId });
      if (count.error) throw count.error;
      const rows = user
        ? await supabase.from('listing_likes').select('user_id').eq('listing_id', listingId).eq('user_id', user.id)
        : { data: [] };
      return { count: Number(count.data ?? 0), liked: (rows.data ?? []).some((r) => r.user_id === user?.id) };
    },
  });

  const liked = Boolean(data?.liked);

  return (
    <div className="space-y-2">
      <Button
        variant="outline"
        disabled={!user}
        aria-label={liked ? 'Unlike product' : 'Like product'}
        onClick={async () => {
          if (!user) return;
          setError('');
          const r = liked
            ? await supabase.from('listing_likes').delete().eq('listing_id', listingId).eq('user_id', user.id)
            : await supabase.from('listing_likes').insert({ listing_id: listingId, user_id: user.id });
          if (r.error) setError('Could not update like.');
          else await qc.invalidateQueries({ queryKey: ['product-likes', listingId] });
        }}
      >
        <Heart className={liked ? 'size-4 fill-primary text-primary' : 'size-4'} />
        {data?.count ?? 0} likes
      </Button>
      {error && <p role="alert" className="text-xs text-destructive">{error}</p>}
    </div>
  );
}
