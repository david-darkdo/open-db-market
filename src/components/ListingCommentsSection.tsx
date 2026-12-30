import { Link } from '@tanstack/react-router';
import { useQuery } from '@tanstack/react-query';
import { Gift, MessageSquare } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useNavigate } from '@tanstack/react-router';
import { useAuth } from '@/lib/auth';
import { fetchListingComments, type SocialEntityType } from '@/lib/social';

/**
 * Compact listing-page conversation entry card.
 * Keeps product & service pages fast and uncluttered while routing directly into
 * the dedicated listing conversation screen (`/conversation/$entityType/$slug`).
 */
export function ListingCommentsSection({
  entityType,
  entityId,
  listingSlug,
  listingTitle,
  redirectPath,
}: {
  entityType: SocialEntityType;
  entityId: string;
  listingSlug?: string;
  listingTitle: string;
  redirectPath: string;
}) {
  const { user } = useAuth();
  const navigate = useNavigate();

  const resolvedSlug =
    listingSlug?.trim() || redirectPath.split('/').filter(Boolean).pop() || '';

  const { data, isLoading } = useQuery({
    queryKey: ['listing-comments', entityType, entityId, 'summary', user?.id ?? 'anon'],
    enabled: Boolean(entityId),
    queryFn: () =>
      fetchListingComments({
        entityType,
        entityId,
        limit: 1,
        offset: 0,
      }),
  });

  const totalCount = data?.total_count ?? 0;

  return (
    <section id="listing-discussion" aria-label={`Discussion for ${listingTitle}`} className="mt-6">
      <div className="flex items-center gap-2 rounded-full border bg-card px-3 py-2 shadow-xs">
        <button type="button" aria-label={`Open ${totalCount} comments and questions`} onClick={()=>navigate({to:'/conversation/$entityType/$slug',params:{entityType,slug:resolvedSlug}})} className="inline-flex min-w-0 flex-1 items-center gap-2 text-left">
          <MessageSquare className="size-4 shrink-0 text-muted-foreground"/>
          <span className="truncate text-sm text-muted-foreground">Add comments or questions</span>
          <span className="ml-auto rounded-full bg-secondary px-2 py-0.5 text-xs font-bold text-foreground">{isLoading?'…':totalCount}</span>
        </button>
        <Button type="button" size="icon" variant="ghost" className="size-9 shrink-0 rounded-full text-amber-600" aria-label="Open conversation and send a gift" onClick={()=>navigate({to:'/conversation/$entityType/$slug',params:{entityType,slug:resolvedSlug},search:{}})}>
          <Gift className="size-5"/>
        </Button>
      </div>
    </section>
  );
}
