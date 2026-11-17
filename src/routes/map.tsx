import { createFileRoute, redirect } from '@tanstack/react-router';

// Redirect /map to the unified location search experience
export const Route = createFileRoute('/map')({
  beforeLoad: () => {
    throw redirect({ to: '/search', search: { tab: 'location' } });
  },
});
