import { createFileRoute, notFound, stripSearchParams } from "@tanstack/react-router";
import { queryOptions, useSuspenseQuery } from "@tanstack/react-query";
import { z } from "zod";
import {
  buildLocationLandingHead,
  getLocationLandingFn,
} from "@/lib/location-seo.functions";
import { unavailableHead } from "@/lib/seo";
import { LocationLandingView } from "@/components/LocationLandingView";
import { PageErrorState } from "@/components/PageErrorState";

const searchDefaults = { page: 1 };
const searchSchema = z.object({
  page: z.coerce.number().int().min(1).default(1).catch(1),
});

const landingQuery = (country: string, location: string, category: string, sub: string, page: number) =>
  queryOptions({
    queryKey: ["geo-landing", country, location, category, sub, page],
    queryFn: async () => {
      const res = await getLocationLandingFn({
        data: { countrySlug: country, locationSlug: location, categorySlug: category, subSlug: sub, page },
      });
      if (!res) throw notFound();
      return res;
    },
  });

export const Route = createFileRoute("/l/$country/$location/$category/$sub")({
  validateSearch: searchSchema,
  search: { middlewares: [stripSearchParams(searchDefaults)] },
  loaderDeps: ({ search }) => ({ page: search.page }),
  loader: ({ context, params, deps }) =>
    context.queryClient.ensureQueryData(
      landingQuery(params.country, params.location, params.category, params.sub, deps.page),
    ),
  head: ({ loaderData }) =>
    loaderData ? buildLocationLandingHead(loaderData) : unavailableHead("Location page unavailable"),
  notFoundComponent: () => <p className="p-10 text-sm text-muted-foreground">Location page not found.</p>,
  errorComponent: () => (
    <PageErrorState
      title="Unable to load this location page."
      message="Check your connection and try again."
      buttonLabel="Reload page"
      secondaryHome
    />
  ),
  component: LocationSubcategoryLandingRoute,
});

function LocationSubcategoryLandingRoute() {
  const { country, location, category, sub } = Route.useParams();
  const { page } = Route.useSearch();
  const { data } = useSuspenseQuery(landingQuery(country, location, category, sub, page));
  return <LocationLandingView data={data} />;
}
