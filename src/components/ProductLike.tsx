import { useRef, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from '@tanstack/react-router';
import { Heart } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/integrations/supabase/client';

type LikeState = { count: number; liked: boolean };

/**
 * Product like control.
 * Uses an atomic SECURITY DEFINER toggle RPC with optimistic UI updates and singleflight lock.
 * Shows aggregate like count only; individual member identities are never exposed.
 */
export function ProductLike({ listingId }: { listingId: string; isOwner?: boolean }) {
  const { user } = useAuth();
  const qc = useQueryClient();
  const [notice, setNotice] = useState('');
  const [pending, setPending] = useState(false);
  const lockRef = useRef(false);
  const queryKey = ['product-likes', listingId, user?.id] as const;

  const { data } = useQuery<LikeState>({
    queryKey,
    staleTime: 30_000,
    queryFn: async () => {
      const count = await supabase.rpc('product_like_count', { p_listing: listingId });
      if (count.error) throw count.error;
      const rows = user
        ? await supabase
            .from('listing_likes')
            .select('user_id')
            .eq('listing_id', listingId)
            .eq('user_id', user.id)
        : { data: [] };
      return {
        count: Number(count.data ?? 0),
        liked: (rows.data ?? []).some((r) => r.user_id === user?.id),
      };
    },
  });

  const liked = Boolean(data?.liked);
  const count = Number(data?.count ?? 0);

  const handleToggle = async () => {
    setNotice('');
    if (!user) {
      setNotice('Sign in to like this product.');
      return;
    }
    if (lockRef.current) return;
    lockRef.current = true;
    setPending(true);

    const prevState: LikeState = data ?? { count, liked };
    const nextLiked = !prevState.liked;
    const optimisticState: LikeState = {
      liked: nextLiked,
      count: Math.max(0, prevState.count + (nextLiked ? 1 : -1)),
    };
    qc.setQueryData<LikeState>(queryKey, optimisticState);

    try {
      const { data: rpcData, error } = await (supabase as any).rpc('toggle_listing_like', {
        p_listing: listingId,
        p_desired: nextLiked,
      });
      if (error) throw error;
      if (rpcData && typeof rpcData === 'object') {
        qc.setQueryData<LikeState>(queryKey, {
          liked: Boolean((rpcData as any).liked ?? nextLiked),
          count: Math.max(0, Number((rpcData as any).count ?? optimisticState.count)),
        });
      } else {
        void qc.invalidateQueries({ queryKey: ['product-likes', listingId] });
      }
    } catch {
      qc.setQueryData<LikeState>(queryKey, prevState);
      setNotice('Could not save like right now. Please tap again.');
    } finally {
      lockRef.current = false;
      setPending(false);
    }
  };

  return (
    <div className="space-y-1.5">
      <Button
        variant="outline"
        disabled={pending}
        aria-pressed={liked}
        aria-label={liked ? 'Unlike product' : 'Like product'}
        onClick={() => void handleToggle()}
      >
        <Heart className={liked ? 'size-4 fill-primary text-primary' : 'size-4'} />
        {count} likes
      </Button>
      {notice && (
        <p role="status" className="text-xs font-medium text-amber-800 dark:text-amber-300">
          {notice}{' '}
          {!user && (
            <Link to="/auth" className="font-bold text-primary underline underline-offset-2">
              Sign in
            </Link>
          )}
        </p>
      )}
    </div>
  );
}
