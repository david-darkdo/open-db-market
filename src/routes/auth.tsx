import { createFileRoute } from '@tanstack/react-router';
import { ComingNext } from '@/components/ComingNext';
import { pageHead } from '@/lib/demo';
export const Route = createFileRoute('/auth')({ head: () => pageHead('Sign in — coming next', 'Account access is coming next. Explore DB MARKET demo products without an account.'), component: ComingNext });
