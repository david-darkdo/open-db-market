import { createFileRoute, notFound, redirect, stripSearchParams } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { z } from 'zod';
import { getCategoryLandingFn } from '@/lib/public.functions';
import { buildSeoHead, unavailableHead } from '@/lib/seo';
import { buildBreadcrumbJsonLd, buildCollectionPageJsonLd } from '@/lib/structured-data';
import { publicMediaUrl } from '@/lib/format';
import { CategoryLandingView } from '@/components/CategoryLandingView';
import { PageErrorState } from '@/components/PageErrorState';

const categoryLandingQuery = (category: string, page: number) =>
  queryOptions({
    queryKey: ['public-category-landing', category, page],
    queryFn: async () => {
      const res = await getCategoryLandingFn({ data: { category, page } });
      if (!res) throw notFound();
      if ('redirectTo' in res) {
        throw redirect({ href: res.redirectTo, statusCode: res.statusCode });
      }
      return res;
    },
    staleTime: 60_000,
  });

export const Route = createFileRoute('/c/$category/')({
  validateSearch: z.object({
    page: z.coerce.number().int().min(1).default(1).catch(1),
  }),
  search: { middlewares: [stripSearchParams({ page: 1 })] },
  loaderDeps: ({ search }) => ({ page: search.page }),
  loader: ({ context, params, deps }) =>
    context.queryClient.ensureQueryData(categoryLandingQuery(params.category, deps.page)),
  head: ({ loaderData, params }) => {
    if (!loaderData || 'redirectTo' in loaderData) return unavailableHead('Category unavailable');
    const cat = loaderData.category;
    const isEmpty = loaderData.total === 0;
    const page = loaderData.page;
    const pageLabel = page > 1 ? ` (Page ${page})` : '';
    const title = `${cat.name}${pageLabel}`;
    const description =
      cat.description ||
      (loaderData.mode === 'service'
        ? `Hire verified ${cat.name.toLowerCase()} specialists and service providers across Nigeria and worldwide on Zitro Market.`
        : `Shop verified ${cat.name.toLowerCase()} from trusted showrooms and suppliers across Nigeria and worldwide on Zitro Market.`);

    const crumbs = [
      { name: 'Home', path: '/' },
      ...(loaderData.mode === 'service' ? [{ name: 'Services', path: '/services' }] : []),
      { name: cat.name, path: `/c/${params.category}` },
    ];
    const breadcrumbLd = buildBreadcrumbJsonLd(crumbs);
    const items =
      loaderData.mode === 'service'
        ? loaderData.services.map((s: any) => ({ name: s.title, url: `/service/${s.slug}` }))
        : loaderData.products.map((p: any) => ({ name: p.title, url: `/p/${p.slug}` }));
    const collectionLd = buildCollectionPageJsonLd({
      name: cat.name,
      description,
      path: `/c/${params.category}`,
      page,
      items,
    });

    return buildSeoHead({
      title,
      description,
      path: `/c/${params.category}`,
      page,
      image: publicMediaUrl(cat.image_path, 'detail'),
      noindex: isEmpty,
      follow: true,
      jsonLd: [collectionLd, ...(breadcrumbLd ? [breadcrumbLd] : [])],
    });
  },
  errorComponent: () => (
    <PageErrorState
      title="Category could not load."
      message="Check your connection and try again."
      buttonLabel="Reload page"
      secondaryHome
    />
  ),
  notFoundComponent: () => <p className="p-10 text-center text-muted-foreground">Category not found.</p>,
  component: CategoryPage,
});

function CategoryPage() {
  const { category } = Route.useParams();
  const { page } = Route.useSearch();
  const { data } = useSuspenseQuery(categoryLandingQuery(category, page));
  return <CategoryLandingView data={data} />;
}
