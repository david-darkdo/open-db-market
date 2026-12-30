import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { describe, expect, it, vi } from 'vitest';

const mockRpc = vi.fn();

vi.mock('@/integrations/supabase/client', () => ({
  supabase: {
    rpc: (...args: any[]) => mockRpc(...args),
  },
}));

import { AdminCsDoNotTouchPanel } from '@/components/admin/AdminCsDoNotTouchPanel';

describe('AdminCsDoNotTouchPanel Section 1 -> Section 2 workflow', () => {
  it('lists all registered platform accounts in Section 1 dropdown, filters by search, and exposes only marked Do Not Touch accounts in Section 2', async () => {
    const protectedSet = new Set<string>();
    const allUsers = [
      {
        user_id: 'user-alice',
        display_name: 'Alice Owner',
        store_name: 'Alice Building Store',
        email: 'alice@example.com',
        phone: '+2348011111111',
        city_name: 'Abuja',
        country_code: 'NG',
        total_count: 2,
      },
      {
        user_id: 'user-bob',
        display_name: 'Bob Trader',
        store_name: 'Bob Doors Depot',
        email: 'bob@example.com',
        phone: '+2348022222222',
        city_name: 'Enugu',
        country_code: 'NG',
        total_count: 2,
      },
    ];

    mockRpc.mockImplementation(async (fn: string, params: Record<string, any>) => {
      if (fn === 'admin_list_accounts_v2') {
        const term = String(params?.p_q ?? '').trim().toLowerCase();
        const filtered = term
          ? allUsers.filter((u) =>
              `${u.store_name} ${u.display_name} ${u.email}`.toLowerCase().includes(term),
            )
          : allUsers;
        return { data: filtered, error: null };
      }

      if (fn === 'admin_cs_set_protection') {
        if (params.p_is_protected) protectedSet.add(params.p_target_user_id);
        else protectedSet.delete(params.p_target_user_id);
        return { data: null, error: null };
      }

      if (fn === 'admin_cs_do_not_touch_ledger') {
        const restricted = allUsers
          .filter((u) => protectedSet.has(u.user_id))
          .map((u) => ({
            user_id: u.user_id,
            subject_kind: 'product_merchant',
            display_name: u.display_name,
            store_name: u.store_name,
            email: u.email,
            phone: u.phone,
            lifecycle_stage: 'catalogue_growth',
            lifecycle_stage_label: 'Catalogue Growth',
            stage_group: 'growing_catalogue',
            stage_group_label: 'Building Catalogue',
            attention_state: 'do_not_touch',
            protected_reason: 'VIP Founder Strategic Hold',
            protected_by: 'founder-1',
            protected_by_name: 'Founder',
            protected_at: '2026-12-30T08:45:00Z',
            active_authorisations_count: 0,
          }));
        return {
          data: {
            accounts: restricted,
            opted_out_accounts: [],
            authorisations: [],
            audit_logs: [],
          },
          error: null,
        };
      }

      return { data: null, error: null };
    });

    const qc = new QueryClient({
      defaultOptions: { queries: { retry: false } },
    });

    render(
      <QueryClientProvider client={qc}>
        <AdminCsDoNotTouchPanel
          activeReps={[
            {
              agent_user_id: 'rep-lois',
              display_name: 'Lois Adaoma',
              cs_display_name: 'Lois',
              email: 'lois@example.com',
              is_enabled: true,
              assignment_role: 'operational',
              country_codes: ['NG'],
              region_ids: [],
              city_ids: [],
              locality_ids: [],
              region_names: ['FCT'],
              city_names: [],
              locality_names: [],
              note: null,
              updated_at: '2026-12-30T00:00:00Z',
              created_at: '2026-12-30T00:00:00Z',
              contacts_total: 0,
              contacts_30d: 0,
              inspections_count: 0,
              showrooms_completed: 0,
              conversions_count: 0,
              open_escalations: 0,
              overdue_follow_ups: 0,
              assigned_businesses_count: 0,
              overdue_attention_count: 0,
              last_activity_at: null,
            },
          ]}
          onMutated={() => {}}
        />
      </QueryClientProvider>,
    );

    const section1Select = (await screen.findByLabelText(
      'Select platform account to mark Do Not Touch',
    )) as HTMLSelectElement;

    await waitFor(() => {
      expect(within(section1Select).getByText(/Alice Building Store/)).toBeInTheDocument();
      expect(within(section1Select).getByText(/Bob Doors Depot/)).toBeInTheDocument();
    });

    const section2Select = screen.getByLabelText(
      'Select restricted account for contact authorisation',
    ) as HTMLSelectElement;
    expect(within(section2Select).queryByText(/Alice Building Store/)).toBeNull();
    expect(within(section2Select).queryByText(/Bob Doors Depot/)).toBeNull();

    // Filter Section 1 by name and confirm Bob drops out of filtered dropdown options
    const searchInput = screen.getByPlaceholderText(
      'Search business, owner name, phone or email…',
    );
    fireEvent.change(searchInput, { target: { value: 'Alice' } });
    await waitFor(() => {
      expect(within(section1Select).getByText(/Alice Building Store/)).toBeInTheDocument();
      expect(within(section1Select).queryByText(/Bob Doors Depot/)).toBeNull();
    });

    // Pick Alice from Section 1 dropdown, enter mandatory reason, and mark Do Not Touch
    fireEvent.change(section1Select, { target: { value: 'user-alice' } });
    const reasonInput = screen.getByPlaceholderText(
      'e.g. Direct founder-managed strategic account — do not call unless authorised',
    );
    fireEvent.change(reasonInput, { target: { value: 'VIP Founder Strategic Hold' } });
    fireEvent.click(screen.getByRole('button', { name: /Mark Do Not Touch/i }));

    await waitFor(() => {
      expect(within(section2Select).getByText(/Alice Building Store/)).toBeInTheDocument();
    });
    expect(within(section2Select).queryByText(/Bob Doors Depot/)).toBeNull();
  });
});
