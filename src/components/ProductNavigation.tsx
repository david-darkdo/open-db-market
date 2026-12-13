import { Fragment } from "react";
import { Link } from "@tanstack/react-router";
import type {
  ProductBreadcrumbCrumb,
  ProductNavigationResolution,
} from "@/lib/product-navigation";

function BreadcrumbAnchor({
  crumb,
  categorySlug,
  subcategorySlug,
}: {
  crumb: ProductBreadcrumbCrumb;
  categorySlug?: string | null;
  subcategorySlug?: string | null;
}) {
  if (crumb.isCurrent || crumb.kind === "product") {
    return (
      <span
        className="min-w-0 max-w-full truncate font-semibold text-foreground"
        aria-current="page"
      >
        {crumb.name}
      </span>
    );
  }

  if (crumb.kind === "home") {
    return (
      <Link to="/" className="font-medium hover:text-primary">
        {crumb.name}
      </Link>
    );
  }

  if (crumb.kind === "category" && categorySlug) {
    return (
      <Link
        to="/c/$category"
        params={{ category: categorySlug }}
        className="font-medium hover:text-primary"
      >
        {crumb.name}
      </Link>
    );
  }

  if (crumb.kind === "subcategory" && categorySlug && subcategorySlug) {
    return (
      <Link
        to="/c/$category/$sub"
        params={{ category: categorySlug, sub: subcategorySlug }}
        className="font-medium hover:text-primary"
      >
        {crumb.name}
      </Link>
    );
  }

  return (
    <a href={crumb.path} className="font-medium hover:text-primary">
      {crumb.name}
    </a>
  );
}

/**
 * Server-rendered product breadcrumb matching BreadcrumbList JSON-LD 1:1.
 * Wraps cleanly on narrow mobile screens and truncates only the final product name.
 */
export function ProductBreadcrumb({
  navigation,
  categorySlug,
  subcategorySlug,
}: {
  navigation: ProductNavigationResolution;
  categorySlug?: string | null;
  subcategorySlug?: string | null;
}) {
  const separator = navigation.enhanced ? "\u203A" : "/";

  return (
    <nav
      aria-label="Breadcrumb"
      className="mb-4 flex max-w-full flex-wrap items-center gap-x-1.5 gap-y-1 text-xs text-muted-foreground"
    >
      {navigation.breadcrumbs.map((crumb, idx) => (
        <Fragment key={`${crumb.kind}:${crumb.path}`}>
          {idx > 0 && (
            <span aria-hidden="true" className="select-none text-muted-foreground/70">
              {separator}
            </span>
          )}
          <BreadcrumbAnchor
            crumb={crumb}
            categorySlug={categorySlug}
            subcategorySlug={subcategorySlug}
          />
        </Fragment>
      ))}
    </nav>
  );
}

/**
 * Contextual geographic discovery text links displayed directly under the product
 * location and before the product description.
 */
export function ProductLocationLinks({
  navigation,
}: {
  navigation: ProductNavigationResolution;
}) {
  if (!navigation.enhanced) {
    if (!navigation.legacyContextualLanding) return null;
    return (
      <p className="mt-1.5 text-xs">
        <a
          href={navigation.legacyContextualLanding.path}
          className="font-semibold text-primary hover:underline"
        >
          {navigation.legacyContextualLanding.label} &rarr;
        </a>
      </p>
    );
  }

  if (!navigation.locationCategoryLink && !navigation.countryCategoryLink) {
    return null;
  }

  return (
    <div className="mt-1.5 flex flex-col items-start gap-0.5" data-testid="product-location-links">
      {navigation.locationCategoryLink && (
        <a
          href={navigation.locationCategoryLink.path}
          className="inline-flex min-h-8 items-center py-0.5 text-sm font-semibold text-primary hover:underline focus-visible:outline-2 focus-visible:outline-ring"
        >
          {navigation.locationCategoryLink.label} &rarr;
        </a>
      )}
      {navigation.countryCategoryLink && (
        <a
          href={navigation.countryCategoryLink.path}
          className="inline-flex min-h-8 items-center py-0.5 text-sm font-semibold text-primary hover:underline focus-visible:outline-2 focus-visible:outline-ring"
        >
          {navigation.countryCategoryLink.label} &rarr;
        </a>
      )}
    </div>
  );
}
