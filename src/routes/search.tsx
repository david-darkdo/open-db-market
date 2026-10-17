import { createFileRoute, Link } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { MarketSearch } from '@/components/MarketSearch';
import { ListingCard } from '@/components/ListingCard';
import { searchListingsFn } from '@/lib/public.functions';
import { pageHead } from '@/lib/seo';
const searchQuery = (q:string,category:string) => queryOptions({queryKey:['public-search',q,category],queryFn:()=>searchListingsFn({data:{q,category}})});
export const Route=createFileRoute('/search')({validateSearch:(s:Record<string,unknown>)=>({q:typeof s['q']==='string'?s['q']:'',category:typeof s['category']==='string'?s['category']:''}),loaderDeps:({search})=>search,loader:({context,deps})=>context.queryClient.ensureQueryData(searchQuery(deps.q,deps.category)),head:()=>pageHead('Explore products','Discover published products from Open Markets sellers across Nigeria.'),errorComponent:()=> <p role="alert" className="p-10">Search could not load.</p>,notFoundComponent:()=> <p>Search unavailable.</p>,component:SearchPage});
function SearchPage(){const {q,category}=Route.useSearch();const {data}=useSuspenseQuery(searchQuery(q,category));return <main className="mx-auto min-h-[70vh] max-w-6xl px-5 py-10"><Link to="/">Home</Link><h1 className="my-6 text-3xl font-bold">Find the right materials.</h1><MarketSearch key={q} initial={q}/><p className="my-6 text-sm text-muted-foreground">{data.total} published products</p><div className="grid grid-cols-2 gap-4 md:grid-cols-4">{data.rows.map(l=><ListingCard key={l.slug} l={l}/>)}</div>{!data.rows.length && <p className="py-12">No published products match this search.</p>}</main>;}
