import { createFileRoute, notFound, redirect, stripSearchParams } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { z } from 'zod';
import { getCategoryLandingFn } from '@/lib/public.functions';
import { buildSeoHead, unavailableHead } from '@/lib/seo';
import { buildBreadcrumbJsonLd, buildCollectionPageJsonLd } from '@/lib/structured-data';
import { publicMediaUrl } from '@/lib/format';
import { CategoryLandingView } from '@/components/CategoryLandingView';
import { PageErrorState } from '@/components/PageErrorState';

const subcategoryLandingQuery = (category: string, sub: string, page: number) =>
  queryOptions({
    queryKey: ['public-subcategory-landing', category, sub, page],
    queryFn: async () => {
      const res = await getCategoryLandingFn({ data: { category, sub, page } });
      if (!res) throw notFound();
      if ('redirectTo' in res) {
        throw redirect({ href: res.redirectTo, statusCode: res.statusCode });
      }
      if (!res.subcategory) throw notFound();
      return res;
    },
    staleTime: 60_000,
  });

export const Route = createFileRoute('/c/$category/$sub')({
  validateSearch: z.object({
    page: z.coerce.number().int().min(1).default(1).catch(1),
  }),
  search: { middlewares: [stripSearchParams({ page: 1 })] },
  loaderDeps: ({ search }) => ({ page: search.page }),
  loader: ({ context, params, deps }) =>
    context.queryClient.ensureQueryData(subcategoryLandingQuery(params.category, params.sub, deps.page)),
  head: ({ loaderData, params }) => {
    if (!loaderData || 'redirectTo' in loaderData || !loaderData.subcategory) return unavailableHead('Subcategory unavailable');
    const cat = loaderData.category;
    const sub = loaderData.subcategory;
    const isEmpty = loaderData.total === 0;
    const page = loaderData.page;
    const pageLabel = page > 1 ? ` (Page ${page})` : '';
    const title = `${sub.name} — ${cat.name}${pageLabel}`;
    const description =
      sub.description ||
      cat.description ||
      (loaderData.mode === 'service'
        ? `Hire verified ${sub.name.toLowerCase()} specialists in ${cat.name.toLowerCase()} across Nigeria and worldwide on Zitro Market.`
        : `Shop verified ${sub.name.toLowerCase()} in ${cat.name.toLowerCase()} from trusted showrooms across Nigeria and worldwide on Zitro Market.`);

    const crumbs = [
      { name: 'Home', path: '/' },
      ...(loaderData.mode === 'service' ? [{ name: 'Services', path: '/services' }] : []),
      { name: cat.name, path: `/c/${params.category}` },
      { name: sub.name, path: `/c/${params.category}/${params.sub}` },
    ];
    const breadcrumbLd = buildBreadcrumbJsonLd(crumbs);
    const items =
      loaderData.mode === 'service'
        ? loaderData.services.map((s: any) => ({ name: s.title, url: `/service/${s.slug}` }))
        : loaderData.products.map((p: any) => ({ name: p.title, url: `/p/${p.slug}` }));
    const collectionLd = buildCollectionPageJsonLd({
      name: `${sub.name} — ${cat.name}`,
      description,
      path: `/c/${params.category}/${params.sub}`,
      page,
      items,
    });

    return buildSeoHead({
      title,
      description,
      path: `/c/${params.category}/${params.sub}`,
      page,
      image: publicMediaUrl(cat.image_path, 'detail'),
      noindex: isEmpty,
      follow: true,
      jsonLd: [collectionLd, ...(breadcrumbLd ? [breadcrumbLd] : [])],
    });
  },
  errorComponent: () => (
    <PageErrorState
      title="Subcategory could not load."
      message="Check your connection and try again."
      buttonLabel="Reload page"
      secondaryHome
    />
  ),
  notFoundComponent: () => <p className="p-10 text-center text-muted-foreground">Subcategory not found.</p>,
  component: SubcategoryPage,
});

function SubcategoryPage() {
  const { category, sub } = Route.useParams();
  const { page } = Route.useSearch();
  const { data } = useSuspenseQuery(subcategoryLandingQuery(category, sub, page));
  return <CategoryLandingView data={data} />;
}
