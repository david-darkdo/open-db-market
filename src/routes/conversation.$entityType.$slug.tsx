import { z } from 'zod';
import { createFileRoute, Link, notFound, stripSearchParams } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { ListingConversationRoom } from '@/components/ListingConversationRoom';
import { Button } from '@/components/ui/button';
import { getListingConversationFn } from '@/lib/public.functions';
import { publicMediaUrl } from '@/lib/format';
import { buildSeoHead, unavailableHead } from '@/lib/seo';
import type { ListingConversationContext, SocialEntityType } from '@/lib/social';

const conversationSearchSchema = z.object({
  comment: z.string().optional().default('').catch(''),
});

const conversationDefaults = {
  comment: '',
};

const conversationContextQuery = (entityType: string, slug: string) =>
  queryOptions({
    queryKey: ['public-listing-conversation-ssr', entityType, slug],
    queryFn: async () => {
      if (entityType !== 'product' && entityType !== 'service') {
        throw notFound();
      }
      const res = await getListingConversationFn({ data: { entityType, slug } });
      if (!res?.found) {
        throw notFound();
      }
      return res as unknown as ListingConversationContext;
    },
    staleTime: 20_000,
  });

export const Route = createFileRoute('/conversation/$entityType/$slug')({
  validateSearch: conversationSearchSchema,
  search: {
    middlewares: [stripSearchParams(conversationDefaults)],
  },
  loader: ({ context, params }) =>
    context.queryClient.ensureQueryData(
      conversationContextQuery(params.entityType, params.slug)
    ),
  head: ({ loaderData, params }) => {
    if (!loaderData?.found) {
      return unavailableHead('Conversation unavailable');
    }
    return buildSeoHead({
      title: `Conversation — ${loaderData.title}`,
      description: `Questions, buyer comments, and Zitro Coin appreciation with ${loaderData.seller.display_name} on ${loaderData.title}.`,
      path: `/conversation/${params.entityType}/${params.slug}`,
      image: publicMediaUrl(loaderData.primary_image_path, 'detail'),
      noindex: true,
      follow: true,
    });
  },
  errorComponent: () => (
    <main className="mx-auto max-w-2xl px-4 py-16 text-center">
      <p role="alert" className="text-base font-semibold text-foreground">
        Conversation could not load.
      </p>
      <p className="mt-1 text-xs text-muted-foreground">
        Please refresh or return to the marketplace.
      </p>
      <Button asChild variant="outline" className="mt-4">
        <Link to="/" search={{ category: '' }}>
          Explore Marketplace
        </Link>
      </Button>
    </main>
  ),
  notFoundComponent: () => (
    <main className="mx-auto max-w-2xl px-4 py-16 text-center">
      <p role="alert" className="text-base font-semibold text-foreground">
        Listing conversation not found.
      </p>
      <p className="mt-1 text-xs text-muted-foreground">
        This listing is unavailable or may have been unpublished.
      </p>
      <Button asChild variant="outline" className="mt-4">
        <Link to="/" search={{ category: '' }}>
          Back to Marketplace
        </Link>
      </Button>
    </main>
  ),
  component: ConversationRoutePage,
});

function ConversationRoutePage() {
  const { entityType, slug } = Route.useParams();
  const { comment } = Route.useSearch();
  const { data } = useSuspenseQuery(conversationContextQuery(entityType, slug));

  return (
    <ListingConversationRoom
      entityType={entityType as SocialEntityType}
      slug={slug}
      initialContext={data}
      initialCommentId={comment || undefined}
    />
  );
}
