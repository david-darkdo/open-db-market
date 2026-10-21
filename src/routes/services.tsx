import { createFileRoute, Link } from '@tanstack/react-router';
import { Wrench } from 'lucide-react';
import { pageHead } from '@/lib/seo';
import { Button } from '@/components/ui/button';
export const Route = createFileRoute('/services')({ head: () => pageHead('Services — coming next', 'Service provider discovery is coming next to Zitro Market.'), component: () => <main className="mx-auto min-h-[65vh] max-w-6xl px-5 py-20"><Wrench className="mb-6 size-10 text-primary" /><p className="mb-3 text-xs font-bold uppercase text-muted-foreground">Coming next</p><h1 className="text-4xl font-bold">The people behind your project.</h1><p className="my-6 max-w-xl text-muted-foreground">Service provider discovery is not available yet. Explore published products from independent sellers.</p><Button asChild><Link to="/search" search={{ q: '', category: '', niche: '', city: '', scope: 'all' }}>Explore products</Link></Button></main> });
