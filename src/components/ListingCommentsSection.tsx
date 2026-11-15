import { Link } from '@tanstack/react-router';
import { useQuery } from '@tanstack/react-query';
import { ArrowRight, MessageSquare } from 'lucide-react';
import { Button } from '@/components/ui/button';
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
    <section
      id="listing-discussion"
      aria-label={`Discussion for ${listingTitle}`}
      className="mt-8 rounded-2xl border bg-card/85 p-4 sm:p-5 shadow-2xs"
    >
      <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex items-start gap-3 min-w-0">
          <span className="grid size-10 shrink-0 place-items-center rounded-xl bg-primary/10 text-primary">
            <MessageSquare className="size-5" />
          </span>
          <div className="min-w-0">
            <div className="flex items-center gap-2">
              <h2 className="font-display text-base font-extrabold text-foreground">
                Comments &amp; Questions
              </h2>
              <span className="rounded-full bg-secondary px-2.5 py-0.5 text-xs font-extrabold text-foreground">
                {isLoading ? '…' : totalCount}
              </span>
            </div>
            <p className="mt-0.5 text-xs text-muted-foreground">
              {totalCount > 0
                ? 'Join the discussion, ask the seller a question, or show appreciation with Zitro Coins.'
                : 'Ask the seller a question, start a conversation, or send Zitro Coin appreciation.'}
            </p>
          </div>
        </div>

        <Button
          asChild
          size="sm"
          className="h-9 shrink-0 rounded-xl px-4 text-xs font-extrabold shadow-xs"
        >
          <Link
            to="/conversation/$entityType/$slug"
            params={{ entityType, slug: resolvedSlug }}
          >
            <span>Open Conversation</span>
            <ArrowRight className="size-3.5 ml-1.5" />
          </Link>
        </Button>
      </div>
    </section>
  );
}
