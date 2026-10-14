import { createFileRoute } from '@tanstack/react-router';
import { ComingNext } from '@/components/ComingNext';
import { pageHead } from '@/lib/demo';
export const Route = createFileRoute('/sell')({ head: () => pageHead('Seller centre — coming next', 'Seller registration and publishing are coming next to DB MARKET.'), component: () => <ComingNext seller /> });
