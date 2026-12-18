import React from 'react';
import { render, screen } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { describe, expect, it, vi, beforeEach } from 'vitest';

const mockNavigate = vi.fn();

vi.mock('@tanstack/react-router', async (importOriginal) => {
  const actual = await importOriginal<Record<string, any>>();
  return {
    ...actual,
    Link: React.forwardRef<HTMLAnchorElement, any>(({ children, to, ...props }, ref) => (
      <a ref={ref} href={typeof to === 'string' ? to : '#'} {...props}>
        {children}
      </a>
    )),
    useNavigate: () => mockNavigate,
  };
});

import { Route } from '../routes/subscription';
const RetiredSubscriptionPage = (Route as any).options?.component ?? (Route as any).component;

describe('Retired /subscription route handoff', () => {
  let queryClient: QueryClient;

  beforeEach(() => {
    queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false } },
    });
    mockNavigate.mockReset();
  });

  it('redirects customer visits cleanly to /wallet without initiating subscription checkout', () => {
    render(
      <QueryClientProvider client={queryClient}>
        <RetiredSubscriptionPage />
      </QueryClientProvider>
    );

    expect(screen.getByText(/Zitro Market Now Runs on Zitro Coins/i)).toBeDefined();
    expect(screen.getByText(/Customer subscription plans and monthly checkout have been retired/i)).toBeDefined();
    const walletLink = screen.getByRole('link', { name: /Open Zitro Coin Wallet/i });
    expect(walletLink.getAttribute('href')).toBe('/wallet');
    expect(screen.queryByText(/Pay with Bank Transfer/i)).toBeNull();
    expect(screen.queryByText(/Pay with Zitro Coins/i)).toBeNull();
    expect(mockNavigate).toHaveBeenCalledWith({ to: '/wallet', replace: true });
  });
});
