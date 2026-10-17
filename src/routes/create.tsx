import { createFileRoute, redirect } from '@tanstack/react-router';

// The central Create button opens the seller creation flow.
export const Route = createFileRoute('/create')({
  beforeLoad: () => {
    throw redirect({ to: '/sell', search: { new: true } });
  },
});
