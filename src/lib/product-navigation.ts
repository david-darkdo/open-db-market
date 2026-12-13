export type ProductNavGeoInput = {
  countryCode?: string | null;
  countryName?: string | null;
  countrySlug?: string | null;
  regionName?: string | null;
  regionSlug?: string | null;
  cityName?: string | null;
  citySlug?: string | null;
  metroCityName?: string | null;
  metroCitySlug?: string | null;
  localityName?: string | null;
  localitySlug?: string | null;
};

export type ProductNavTaxonomyNode = {
  name: string;
  slug: string;
};

export type ProductNavLink = {
  path: string;
  label: string;
};

export type ProductBreadcrumbKind =
  | "home"
  | "category"
  | "category_in_location"
  | "subcategory"
  | "subcategory_in_location"
  | "product";

export type ProductBreadcrumbCrumb = {
  name: string;
  path: string;
  kind: ProductBreadcrumbKind;
  isCurrent?: boolean;
};

export type ProductNavigationResolution = {
  enhanced: boolean;
  canonicalLocationName: string | null;
  canonicalLocationSlug: string | null;
  breadcrumbs: ProductBreadcrumbCrumb[];
  locationCategoryLink: ProductNavLink | null;
  countryCategoryLink: ProductNavLink | null;
  legacyContextualLanding: ProductNavLink | null;
};

function clean(value: string | null | undefined): string | null {
  const trimmed = (value ?? "").trim();
  return trimmed.length > 0 ? trimmed : null;
}

/**
 * Resolve the canonical discovery location (metro -> city -> region) for geographic
 * product breadcrumbs and location-category links. Never emits a neighbourhood/district
 * such as Dei-Dei when a parent canonical metropolitan city such as Abuja exists.
 */
export function resolveCanonicalDiscoveryLocation(
  geo: ProductNavGeoInput | null | undefined,
): { slug: string; name: string } | null {
  if (!geo) return null;

  const metroSlug = clean(geo.metroCitySlug);
  const metroName = clean(geo.metroCityName);
  if (metroSlug && metroName) {
    return { slug: metroSlug, name: metroName };
  }

  const citySlug = clean(geo.citySlug);
  const cityName = clean(geo.cityName);
  if (citySlug && cityName) {
    return { slug: citySlug, name: cityName };
  }

  const regionSlug = clean(geo.regionSlug);
  const regionName = clean(geo.regionName);
  if (regionSlug && regionName) {
    return { slug: regionSlug, name: regionName };
  }

  return null;
}

export function buildLegacyContextualCandidates(input: {
  category?: ProductNavTaxonomyNode | null;
  subcategory?: ProductNavTaxonomyNode | null;
  geo?: ProductNavGeoInput | null;
}): ProductNavLink[] {
  const countrySlug = clean(input.geo?.countrySlug);
  const catSlug = clean(input.category?.slug);
  const catName = clean(input.category?.name);
  if (!countrySlug || !catSlug || !catName) return [];

  const subSlug = clean(input.subcategory?.slug);
  const subName = clean(input.subcategory?.name);
  const canonLoc = resolveCanonicalDiscoveryLocation(input.geo);
  const countryName = clean(input.geo?.countryName);
  const regionSlug = clean(input.geo?.regionSlug);
  const regionName = clean(input.geo?.regionName);

  const candidates: ProductNavLink[] = [];
  if (canonLoc && subSlug && subName) {
    candidates.push({
      path: `/l/${countrySlug}/${canonLoc.slug}/${catSlug}/${subSlug}`,
      label: `More ${subName} in ${canonLoc.name}`,
    });
  }
  if (canonLoc) {
    candidates.push({
      path: `/l/${countrySlug}/${canonLoc.slug}/${catSlug}`,
      label: `More ${catName} in ${canonLoc.name}`,
    });
  }
  if (regionSlug && regionName && regionSlug !== canonLoc?.slug && subSlug && subName) {
    candidates.push({
      path: `/l/${countrySlug}/${regionSlug}/${catSlug}/${subSlug}`,
      label: `More ${subName} in ${regionName}`,
    });
  }
  if (regionSlug && regionName && regionSlug !== canonLoc?.slug) {
    candidates.push({
      path: `/l/${countrySlug}/${regionSlug}/${catSlug}`,
      label: `More ${catName} in ${regionName}`,
    });
  }
  if (countryName) {
    candidates.push({
      path: `/l/${countrySlug}/${catSlug}`,
      label: `More ${catName} in ${countryName}`,
    });
  }
  return candidates;
}

export function collectProductLandingCandidatePaths(input: {
  category?: ProductNavTaxonomyNode | null;
  subcategory?: ProductNavTaxonomyNode | null;
  geo?: ProductNavGeoInput | null;
}): string[] {
  const paths = new Set<string>();
  const countrySlug = clean(input.geo?.countrySlug);
  const catSlug = clean(input.category?.slug);
  const subSlug = clean(input.subcategory?.slug);
  const canonLoc = resolveCanonicalDiscoveryLocation(input.geo);

  if (countrySlug && catSlug) {
    paths.add(`/l/${countrySlug}/${catSlug}`);
    if (canonLoc) {
      paths.add(`/l/${countrySlug}/${canonLoc.slug}/${catSlug}`);
      if (subSlug) {
        paths.add(`/l/${countrySlug}/${canonLoc.slug}/${catSlug}/${subSlug}`);
      }
    }
  }

  for (const cand of buildLegacyContextualCandidates(input)) {
    paths.add(cand.path);
  }

  return [...paths];
}

/**
 * Pure, deterministic resolver shared between SSR head (BreadcrumbList JSON-LD) and
 * visible product navigation (HTML breadcrumb + independent location/country links)
 * so visible crumbs and structured data can never drift apart.
 */
export function resolveProductNavigation(input: {
  slug: string;
  title: string;
  category?: ProductNavTaxonomyNode | null;
  subcategory?: ProductNavTaxonomyNode | null;
  geo?: ProductNavGeoInput | null;
  eligibleLandingPaths: Iterable<string>;
  locationSeoPagesEnabled: boolean;
  enhancedBreadcrumbEnabled: boolean;
}): ProductNavigationResolution {
  const catSlug = clean(input.category?.slug);
  const catName = clean(input.category?.name);
  const subSlug = clean(input.subcategory?.slug);
  const subName = clean(input.subcategory?.name);
  const countrySlug = clean(input.geo?.countrySlug);
  const countryName = clean(input.geo?.countryName);
  const canonLoc = resolveCanonicalDiscoveryLocation(input.geo);

  const eligibleSet = new Set(
    Array.from(input.eligibleLandingPaths, (p) => p.trim()).filter(Boolean),
  );

  const canResolveLocationPages = Boolean(input.locationSeoPagesEnabled && countrySlug && catSlug && catName);

  const catInLocPath =
    canResolveLocationPages && canonLoc ? `/l/${countrySlug}/${canonLoc.slug}/${catSlug}` : null;
  const subInLocPath =
    canResolveLocationPages && canonLoc && subSlug && subName
      ? `/l/${countrySlug}/${canonLoc.slug}/${catSlug}/${subSlug}`
      : null;
  const countryCatPath =
    canResolveLocationPages && countryName ? `/l/${countrySlug}/${catSlug}` : null;

  const isCatInLocEligible = Boolean(catInLocPath && eligibleSet.has(catInLocPath));
  const isSubInLocEligible = Boolean(subInLocPath && eligibleSet.has(subInLocPath));
  const isCountryCatEligible = Boolean(countryCatPath && eligibleSet.has(countryCatPath));

  const enhanced = Boolean(input.enhancedBreadcrumbEnabled);

  const breadcrumbs: ProductBreadcrumbCrumb[] = [
    { name: "Home", path: "/", kind: "home" },
  ];

  if (catSlug && catName) {
    breadcrumbs.push({
      name: catName,
      path: `/c/${catSlug}`,
      kind: "category",
    });

    if (enhanced && isCatInLocEligible && catInLocPath && canonLoc) {
      breadcrumbs.push({
        name: `${catName} in ${canonLoc.name}`,
        path: catInLocPath,
        kind: "category_in_location",
      });
    }

    if (subSlug && subName) {
      breadcrumbs.push({
        name: subName,
        path: `/c/${catSlug}/${subSlug}`,
        kind: "subcategory",
      });

      if (enhanced && isSubInLocEligible && subInLocPath && canonLoc) {
        breadcrumbs.push({
          name: `${subName} in ${canonLoc.name}`,
          path: subInLocPath,
          kind: "subcategory_in_location",
        });
      }
    }
  }

  breadcrumbs.push({
    name: input.title,
    path: `/p/${input.slug}`,
    kind: "product",
    isCurrent: true,
  });

  // Resolve the two under-location links strictly independently (Section 3C)
  const locationCategoryLink: ProductNavLink | null =
    enhanced && isCatInLocEligible && catInLocPath && catName && canonLoc
      ? { path: catInLocPath, label: `More ${catName} in ${canonLoc.name}` }
      : null;

  const countryCategoryLink: ProductNavLink | null =
    enhanced && isCountryCatEligible && countryCatPath && catName && countryName
      ? { path: countryCatPath, label: `${catName} in ${countryName}` }
      : null;

  const legacyContextualLanding: ProductNavLink | null =
    !enhanced && input.locationSeoPagesEnabled
      ? buildLegacyContextualCandidates(input).find((c) => eligibleSet.has(c.path)) ?? null
      : null;

  return {
    enhanced,
    canonicalLocationName: canonLoc?.name ?? null,
    canonicalLocationSlug: canonLoc?.slug ?? null,
    breadcrumbs,
    locationCategoryLink,
    countryCategoryLink,
    legacyContextualLanding,
  };
}
