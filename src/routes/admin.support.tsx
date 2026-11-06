import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  ArrowDown,
  ArrowUp,
  BookOpen,
  CheckCircle2,
  Eye,
  HelpCircle,
  Lock,
  MessageCircle,
  Pencil,
  PhoneCall,
  Plus,
  Send,
  Trash2,
} from 'lucide-react';
import { toast } from 'sonner';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import { Label } from '@/components/ui/label';
import { AdminHeader, adminSelect } from '@/components/AdminUI';
import { fmtDate } from '@/lib/admin';
import { FAQ_CATEGORIES, GUIDE_CATEGORIES } from '@/lib/support.functions';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/support')({
  head: () =>
    pageHead('Customer Support & Knowledge Base', 'Manage support cases, callbacks, FAQs, and Marketplace Guides.', {
      noindex: true,
    }),
  component: AdminSupportPage,
});

function AdminSupportPage() {
  const [activeTab, setActiveTab] = useState<'cases' | 'cms'>('cases');

  return (
    <main className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <AdminHeader
          title="Support Command Center & Knowledge Base"
          description="Manage customer support conversations, callback requests, WhatsApp escalations, official FAQs, and Marketplace Guide & Policies."
        />
        <div className="flex flex-wrap gap-2">
          <Button asChild variant="outline" size="sm">
            <Link to="/support">
              <Eye className="size-3.5" />
              <span>Public Support Centre</span>
            </Link>
          </Button>
          <Button asChild variant="outline" size="sm">
            <Link to="/support/chat">
              <MessageCircle className="size-3.5" />
              <span>Support Chat View</span>
            </Link>
          </Button>
        </div>
      </div>

      {/* Main Section Switcher */}
      <div className="flex flex-wrap gap-2 border-b pb-3">
        <button
          type="button"
          onClick={() => setActiveTab('cases')}
          className={`inline-flex items-center gap-2 rounded-full px-4 py-2 text-xs font-bold transition ${
            activeTab === 'cases'
              ? 'bg-primary text-primary-foreground shadow-xs'
              : 'bg-secondary text-muted-foreground hover:text-foreground'
          }`}
        >
          <MessageCircle className="size-4" />
          <span>Support Cases &amp; Callback Queue</span>
        </button>

        <button
          type="button"
          onClick={() => setActiveTab('cms')}
          className={`inline-flex items-center gap-2 rounded-full px-4 py-2 text-xs font-bold transition ${
            activeTab === 'cms'
              ? 'bg-primary text-primary-foreground shadow-xs'
              : 'bg-secondary text-muted-foreground hover:text-foreground'
          }`}
        >
          <BookOpen className="size-4" />
          <span>FAQ &amp; Marketplace Guide CMS</span>
        </button>
      </div>

      {activeTab === 'cases' ? <SupportCasesManager /> : <SupportKnowledgeBaseCms />}
    </main>
  );
}

function SupportCasesManager() {
  const qc = useQueryClient();
  const [statusFilter, setStatusFilter] = useState<string>('all');
  const [topicFilter, setTopicFilter] = useState<string>('all');
  const [q, setQ] = useState('');
  const [selectedCaseId, setSelectedCaseId] = useState<string | null>(null);
  const [replyBody, setReplyBody] = useState('');
  const [isInternalNote, setIsInternalNote] = useState(false);
  const [sendingMsg, setSendingMsg] = useState(false);

  // Support WhatsApp number configuration
  const [waNumberInput, setWaNumberInput] = useState('');
  const [waLoaded, setWaLoaded] = useState(false);
  const [savingWa, setSavingWa] = useState(false);

  useQuery({
    queryKey: ['admin-support-wa-setting'],
    queryFn: async () => {
      const { data } = await supabase
        .from('app_settings')
        .select('value')
        .eq('key', 'support_whatsapp_e164')
        .maybeSingle();
      const raw = data?.value as any;
      const val = typeof raw === 'string' ? raw : raw?.phone ?? '';
      if (!waLoaded) {
        setWaNumberInput(val || '');
        setWaLoaded(true);
      }
      return val || '';
    },
  });

  const handleSaveSupportWhatsapp = async (e: React.FormEvent) => {
    e.preventDefault();
    setSavingWa(true);
    try {
      const clean = waNumberInput.trim();
      const { error } = await supabase.from('app_settings').upsert({
        key: 'support_whatsapp_e164',
        value: clean as any,
      });
      if (error) throw error;
      toast.success(clean ? `Support WhatsApp updated to ${clean}` : 'Support WhatsApp cleared');
      void qc.invalidateQueries({ queryKey: ['support-public-content'] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not save support WhatsApp');
    } finally {
      setSavingWa(false);
    }
  };

  const { data: cases = [], isLoading } = useQuery({
    queryKey: ['admin-support-cases', statusFilter, topicFilter],
    queryFn: async () => {
      let query = (supabase.from as any)('support_cases')
        .select('*')
        .order('updated_at', { ascending: false })
        .limit(120);
      if (statusFilter === 'callbacks') {
        query = query.eq('callback_requested', true);
      } else if (statusFilter === 'whatsapp') {
        query = query.eq('preferred_contact_method', 'whatsapp');
      } else if (statusFilter !== 'all') {
        query = query.eq('status', statusFilter);
      }
      if (topicFilter !== 'all') {
        query = query.eq('category', topicFilter);
      }
      const { data, error } = await query;
      if (error) throw error;
      return data ?? [];
    },
  });

  const filteredCases = cases.filter((c: any) => {
    const s = q.trim().toLowerCase();
    if (!s) return true;
    return (
      (c.reference_code ?? '').toLowerCase().includes(s) ||
      (c.contact_name ?? '').toLowerCase().includes(s) ||
      (c.contact_email ?? '').toLowerCase().includes(s) ||
      (c.contact_phone ?? '').toLowerCase().includes(s) ||
      (c.callback_phone ?? '').toLowerCase().includes(s) ||
      (c.initial_message ?? '').toLowerCase().includes(s) ||
      (c.subject ?? '').toLowerCase().includes(s)
    );
  });

  const activeCase = cases.find((c: any) => c.id === selectedCaseId) ?? filteredCases[0] ?? null;

  const { data: messages = [] } = useQuery({
    queryKey: ['admin-support-case-messages', activeCase?.id],
    enabled: Boolean(activeCase?.id),
    queryFn: async () => {
      const { data, error } = await (supabase.from as any)('support_case_messages')
        .select('*')
        .eq('case_id', activeCase.id)
        .order('created_at', { ascending: true });
      if (error) throw error;
      return data ?? [];
    },
  });

  const handleUpdateCaseStatus = async (newStatus: string) => {
    if (!activeCase) return;
    try {
      const { error } = await (supabase.rpc as any)('admin_update_support_case', {
        p_case_id: activeCase.id,
        p_status: newStatus,
        p_assigned_admin_id: null,
        p_internal_note: null,
        p_mark_callback_completed: null,
      });
      if (error) throw error;
      toast.success(`Support case status updated to ${newStatus.replace('_', ' ')}.`);
      void qc.invalidateQueries({ queryKey: ['admin-support-cases'] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Failed to update case');
    }
  };

  const handleToggleCallbackCompleted = async (completed: boolean) => {
    if (!activeCase) return;
    try {
      const { error } = await (supabase.rpc as any)('admin_update_support_case', {
        p_case_id: activeCase.id,
        p_status: completed && activeCase.status === 'new' ? 'in_progress' : activeCase.status,
        p_assigned_admin_id: null,
        p_internal_note: null,
        p_mark_callback_completed: completed,
      });
      if (error) throw error;
      toast.success(completed ? 'Callback marked as completed.' : 'Callback reopened.');
      void qc.invalidateQueries({ queryKey: ['admin-support-cases'] });
      void qc.invalidateQueries({ queryKey: ['admin-support-case-messages', activeCase.id] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Failed to update callback status');
    }
  };

  const handleSendMessage = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!activeCase || !replyBody.trim()) return;
    setSendingMsg(true);
    try {
      const { error } = await (supabase.rpc as any)('add_support_case_message', {
        p_case_id: activeCase.id,
        p_body: replyBody.trim(),
        p_is_internal_note: isInternalNote,
        p_session_id: '',
      });
      if (error) throw error;
      toast.success(isInternalNote ? 'Internal note saved.' : 'Reply sent to customer.');
      setReplyBody('');
      void qc.invalidateQueries({ queryKey: ['admin-support-case-messages', activeCase.id] });
      void qc.invalidateQueries({ queryKey: ['admin-support-cases'] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Failed to send message');
    } finally {
      setSendingMsg(false);
    }
  };

  return (
    <div className="space-y-5">
      {/* Support WhatsApp Number Configuration Bar */}
      <form
        onSubmit={handleSaveSupportWhatsapp}
        className="flex flex-wrap items-end justify-between gap-3 rounded-xl border bg-card p-4"
      >
        <div className="space-y-1 flex-1 min-w-[240px]">
          <Label htmlFor="support-wa-config" className="text-xs font-bold">
            Platform Support WhatsApp Number (E.164, e.g. +2348000000000)
          </Label>
          <p className="text-[11px] text-muted-foreground">
            Used when a customer selects &quot;Continue on WhatsApp&quot; in the Support Conversation page. Leave blank to display the clean offline notice.
          </p>
          <Input
            id="support-wa-config"
            value={waNumberInput}
            onChange={(e) => setWaNumberInput(e.target.value)}
            placeholder="+234..."
            className="max-w-xs h-9 text-xs"
          />
        </div>
        <Button type="submit" size="sm" disabled={savingWa}>
          {savingWa ? 'Saving…' : 'Save Support WhatsApp'}
        </Button>
      </form>

      {/* Filter & Search Bar */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap gap-1.5">
          {(
            [
              { id: 'all', label: 'All Cases' },
              { id: 'new', label: 'New' },
              { id: 'open', label: 'Open' },
              { id: 'in_progress', label: 'In Progress' },
              { id: 'awaiting_support', label: 'Awaiting Support' },
              { id: 'awaiting_customer', label: 'Awaiting Customer' },
              { id: 'callbacks', label: 'Callback Requests' },
              { id: 'whatsapp', label: 'WhatsApp Escalated' },
              { id: 'resolved', label: 'Resolved' },
              { id: 'closed', label: 'Closed' },
            ] as const
          ).map((st) => (
            <button
              key={st.id}
              type="button"
              onClick={() => setStatusFilter(st.id)}
              className={`rounded-full px-3 py-1 text-xs font-semibold transition ${
                statusFilter === st.id
                  ? 'bg-primary text-primary-foreground'
                  : 'bg-secondary text-muted-foreground hover:text-foreground'
              }`}
            >
              {st.label}
            </button>
          ))}
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <select
            aria-label="Filter by topic"
            className={adminSelect + ' h-9 text-xs'}
            value={topicFilter}
            onChange={(e) => setTopicFilter(e.target.value)}
          >
            <option value="all">All Topics</option>
            <option value="buying">Buying &amp; Orders</option>
            <option value="selling">Selling &amp; Showrooms</option>
            <option value="general">Products &amp; Services</option>
            <option value="subscriptions">Subscriptions &amp; Payments</option>
            <option value="verification">Verification &amp; Profile</option>
            <option value="account">Account &amp; Login</option>
            <option value="report">Reporting a Problem</option>
            <option value="other">Other Enquiries</option>
          </select>

          <Input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Search ref #, name, phone, message…"
            className="w-60 h-9 text-xs"
          />
        </div>
      </div>

      {/* Cases Split View */}
      <div className="grid gap-5 md:grid-cols-12">
        {/* Case List */}
        <div className="space-y-2 md:col-span-5 max-h-[640px] overflow-y-auto">
          {isLoading ? (
            <p className="py-8 text-center text-xs text-muted-foreground">Loading support cases…</p>
          ) : filteredCases.length === 0 ? (
            <div className="rounded-xl border bg-card p-8 text-center text-xs text-muted-foreground">
              No support cases match this filter.
            </div>
          ) : (
            filteredCases.map((c: any) => {
              const isSelected = activeCase?.id === c.id;
              return (
                <button
                  key={c.id}
                  type="button"
                  onClick={() => setSelectedCaseId(c.id)}
                  className={`w-full rounded-xl border p-3.5 text-left text-xs transition ${
                    isSelected
                      ? 'border-primary bg-primary/5 shadow-xs'
                      : 'bg-card hover:border-primary/40'
                  }`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-mono font-bold text-primary">{c.reference_code}</span>
                    <span className="rounded-full bg-secondary px-2 py-0.5 text-[10px] font-bold uppercase">
                      {c.status.replace('_', ' ')}
                    </span>
                  </div>
                  <p className="mt-1 font-bold text-foreground line-clamp-1">
                    {c.subject || c.category.toUpperCase()}
                  </p>
                  <p className="mt-0.5 line-clamp-2 text-muted-foreground">{c.initial_message}</p>
                  <div className="mt-2 flex flex-wrap items-center justify-between gap-1.5 text-[10px] text-muted-foreground">
                    <span>{c.contact_name || c.contact_email || c.callback_phone || 'Visitor'}</span>
                    <div className="flex flex-wrap items-center gap-1">
                      {c.callback_requested && (
                        <span
                          className={`inline-flex items-center gap-1 rounded px-1.5 py-0.5 font-bold ${
                            c.callback_completed_at
                              ? 'bg-emerald-500/15 text-emerald-700'
                              : 'bg-amber-500/15 text-amber-700'
                          }`}
                        >
                          <PhoneCall className="size-2.5" />
                          {c.callback_completed_at ? 'Call Done' : `Call: ${c.callback_phone}`}
                        </span>
                      )}
                      {(c.whatsapp_escalated_at || c.preferred_contact_method === 'whatsapp') && (
                        <span className="inline-flex items-center gap-1 rounded bg-emerald-500/15 px-1.5 py-0.5 font-bold text-emerald-700">
                          <MessageCircle className="size-2.5" />
                          WhatsApp
                        </span>
                      )}
                    </div>
                    <span>{fmtDate(c.created_at)}</span>
                  </div>
                </button>
              );
            })
          )}
        </div>

        {/* Case Detail & Conversation Thread */}
        <div className="md:col-span-7">
          {activeCase ? (
            <div className="rounded-2xl border bg-card p-5 space-y-4">
              <div className="flex flex-wrap items-start justify-between gap-3 border-b pb-4">
                <div>
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="font-mono text-sm font-extrabold text-primary">
                      {activeCase.reference_code}
                    </span>
                    <span className="rounded-full bg-secondary px-2.5 py-0.5 text-[10px] font-bold uppercase">
                      Topic: {activeCase.category}
                    </span>
                    <span className="rounded-full bg-muted px-2.5 py-0.5 text-[10px] font-medium uppercase">
                      {activeCase.requester_role}
                    </span>
                    {(activeCase.whatsapp_escalated_at ||
                      activeCase.preferred_contact_method === 'whatsapp') && (
                      <span className="rounded-full bg-emerald-500/15 px-2.5 py-0.5 text-[10px] font-bold text-emerald-700">
                        WhatsApp Escalated
                      </span>
                    )}
                  </div>
                  <h3 className="mt-1 font-display text-lg font-extrabold">
                    {activeCase.subject || 'Support Conversation'}
                  </h3>
                  <p className="mt-0.5 text-xs text-muted-foreground">
                    Contact: <strong>{activeCase.contact_name || 'Not provided'}</strong> · Email:{' '}
                    <strong>{activeCase.contact_email || 'None'}</strong> · Phone:{' '}
                    <strong>{activeCase.callback_phone || activeCase.contact_phone || 'None'}</strong>
                  </p>
                  {activeCase.callback_requested && (
                    <div className="mt-2 flex flex-wrap items-center gap-2 rounded-lg border bg-muted/30 px-3 py-2 text-xs">
                      <PhoneCall className="size-3.5 text-primary" />
                      <span>
                        Callback Phone: <strong>{activeCase.callback_phone}</strong>
                        {activeCase.callback_context ? ` · Note: ${activeCase.callback_context}` : ''}
                      </span>
                      {activeCase.callback_completed_at ? (
                        <Button
                          type="button"
                          size="sm"
                          variant="outline"
                          className="h-7 gap-1 text-[11px] text-emerald-700"
                          onClick={() => void handleToggleCallbackCompleted(false)}
                        >
                          <CheckCircle2 className="size-3" />
                          <span>Completed ({fmtDate(activeCase.callback_completed_at)}) · Reopen</span>
                        </Button>
                      ) : (
                        <Button
                          type="button"
                          size="sm"
                          variant="default"
                          className="h-7 gap-1 text-[11px]"
                          onClick={() => void handleToggleCallbackCompleted(true)}
                        >
                          <CheckCircle2 className="size-3" />
                          <span>Record Callback Completed</span>
                        </Button>
                      )}
                    </div>
                  )}
                </div>

                {/* Status Control */}
                <div className="flex flex-wrap gap-2">
                  <select
                    aria-label="Case Status"
                    className={adminSelect}
                    value={activeCase.status}
                    onChange={(e) => void handleUpdateCaseStatus(e.target.value)}
                  >
                    <option value="new">Status: New</option>
                    <option value="open">Status: Open</option>
                    <option value="in_progress">Status: In Progress</option>
                    <option value="awaiting_support">Status: Awaiting Support</option>
                    <option value="awaiting_customer">Status: Awaiting Customer</option>
                    <option value="escalated">Status: Escalated</option>
                    <option value="resolved">Status: Resolved</option>
                    <option value="closed">Status: Closed</option>
                  </select>
                </div>
              </div>

              {/* Conversation Thread */}
              <div className="max-h-80 space-y-2.5 overflow-y-auto pr-1">
                {messages.map((m: any) => (
                  <div
                    key={m.id}
                    className={`rounded-xl p-3 text-xs ${
                      m.is_internal_note
                        ? 'border border-amber-500/40 bg-amber-500/10'
                        : m.sender_type === 'support_agent'
                          ? 'border border-primary/30 bg-primary/10'
                          : m.sender_type === 'system'
                            ? 'bg-muted/60 text-muted-foreground'
                            : 'border bg-secondary/40'
                    }`}
                  >
                    <div className="flex items-center justify-between text-[10px] font-bold">
                      <span className="uppercase flex items-center gap-1">
                        {m.is_internal_note && <Lock className="size-3 text-amber-700" />}
                        {m.is_internal_note
                          ? 'INTERNAL ADMIN NOTE (Private)'
                          : m.sender_type.replace('_', ' ').toUpperCase()}
                      </span>
                      <span className="text-muted-foreground">{fmtDate(m.created_at)}</span>
                    </div>
                    <p className="mt-1.5 whitespace-pre-wrap text-foreground">{m.body}</p>
                  </div>
                ))}
              </div>

              {/* Reply / Internal Note Composer */}
              <form onSubmit={handleSendMessage} className="space-y-3 border-t pt-4">
                <div className="flex items-center justify-between">
                  <Label htmlFor="admin-case-reply" className="text-xs font-bold">
                    {isInternalNote ? 'Write Private Internal Note' : 'Reply to Customer'}
                  </Label>
                  <label className="flex items-center gap-1.5 text-xs font-semibold cursor-pointer">
                    <input
                      type="checkbox"
                      checked={isInternalNote}
                      onChange={(e) => setIsInternalNote(e.target.checked)}
                    />
                    <span>Internal Note Only (hidden from customer)</span>
                  </label>
                </div>
                <Textarea
                  id="admin-case-reply"
                  rows={3}
                  value={replyBody}
                  onChange={(e) => setReplyBody(e.target.value)}
                  placeholder={
                    isInternalNote
                      ? 'Add internal investigation or callback notes for admins...'
                      : 'Write a clear, helpful reply to the customer...'
                  }
                  required
                />
                <Button type="submit" size="sm" disabled={sendingMsg} className="gap-1.5">
                  <Send className="size-3.5" />
                  <span>
                    {sendingMsg
                      ? 'Saving…'
                      : isInternalNote
                        ? 'Save Internal Note'
                        : 'Send Reply'}
                  </span>
                </Button>
              </form>
            </div>
          ) : (
            <div className="rounded-2xl border bg-card p-10 text-center text-xs text-muted-foreground">
              Select a support case from the queue to inspect or respond.
            </div>
          )}
        </div>
      </div>
    </div>
  );
}

function SupportKnowledgeBaseCms() {
  const qc = useQueryClient();
  const [cmsMode, setCmsMode] = useState<'faqs' | 'guides'>('faqs');
  const [showPreview, setShowPreview] = useState(false);

  // FAQ Editor State
  const [editingFaqId, setEditingFaqId] = useState<string | null>(null);
  const [faqCategory, setFaqCategory] = useState(FAQ_CATEGORIES[0]!.key);
  const [faqQuestion, setFaqQuestion] = useState('');
  const [faqAnswer, setFaqAnswer] = useState('');
  const [faqSortOrder, setFaqSortOrder] = useState('10');
  const [faqPublished, setFaqPublished] = useState(true);
  const [savingFaq, setSavingFaq] = useState(false);

  // Guide Editor State
  const [editingGuideId, setEditingGuideId] = useState<string | null>(null);
  const [guideSlug, setGuideSlug] = useState('');
  const [guideHeading, setGuideHeading] = useState('');
  const [guideShortDesc, setGuideShortDesc] = useState('');
  const [guideCategory, setGuideCategory] = useState(GUIDE_CATEGORIES[0]!.key);
  const [guideBody, setGuideBody] = useState('');
  const [guideSortOrder, setGuideSortOrder] = useState('10');
  const [guidePublished, setGuidePublished] = useState(true);
  const [savingGuide, setSavingGuide] = useState(false);

  const { data: faqs = [] } = useQuery({
    queryKey: ['admin-support-faqs'],
    queryFn: async () => {
      const { data, error } = await (supabase.from as any)('support_faqs')
        .select('*')
        .order('category', { ascending: true })
        .order('sort_order', { ascending: true });
      if (error) throw error;
      return data ?? [];
    },
  });

  const { data: guides = [] } = useQuery({
    queryKey: ['admin-support-guides'],
    queryFn: async () => {
      const { data, error } = await (supabase.from as any)('support_guides')
        .select('*')
        .order('sort_order', { ascending: true });
      if (error) throw error;
      return data ?? [];
    },
  });

  const resetFaqForm = () => {
    setEditingFaqId(null);
    setFaqCategory(FAQ_CATEGORIES[0]!.key);
    setFaqQuestion('');
    setFaqAnswer('');
    setFaqSortOrder('10');
    setFaqPublished(true);
  };

  const handleSaveFaq = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!faqQuestion.trim() || !faqAnswer.trim()) return;
    setSavingFaq(true);
    try {
      const payload = {
        category: faqCategory,
        question: faqQuestion.trim(),
        answer: faqAnswer.trim(),
        sort_order: Number(faqSortOrder) || 10,
        is_published: faqPublished,
        updated_at: new Date().toISOString(),
      };
      if (editingFaqId) {
        const { error } = await (supabase.from as any)('support_faqs')
          .update(payload)
          .eq('id', editingFaqId);
        if (error) throw error;
        toast.success('FAQ updated.');
      } else {
        const { error } = await (supabase.from as any)('support_faqs').insert(payload);
        if (error) throw error;
        toast.success('FAQ created.');
      }
      resetFaqForm();
      void qc.invalidateQueries({ queryKey: ['admin-support-faqs'] });
      void qc.invalidateQueries({ queryKey: ['support-public-content'] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not save FAQ');
    } finally {
      setSavingFaq(false);
    }
  };

  const handleToggleFaqPublish = async (f: any) => {
    const { error } = await (supabase.from as any)('support_faqs')
      .update({ is_published: !f.is_published, updated_at: new Date().toISOString() })
      .eq('id', f.id);
    if (error) toast.error(error.message);
    else {
      toast.success(f.is_published ? 'FAQ unpublished (archived).' : 'FAQ published.');
      void qc.invalidateQueries({ queryKey: ['admin-support-faqs'] });
      void qc.invalidateQueries({ queryKey: ['support-public-content'] });
    }
  };

  const handleMoveFaqOrder = async (f: any, delta: number) => {
    const nextOrder = Math.max(1, (Number(f.sort_order) || 10) + delta);
    const { error } = await (supabase.from as any)('support_faqs')
      .update({ sort_order: nextOrder, updated_at: new Date().toISOString() })
      .eq('id', f.id);
    if (error) toast.error(error.message);
    else {
      void qc.invalidateQueries({ queryKey: ['admin-support-faqs'] });
      void qc.invalidateQueries({ queryKey: ['support-public-content'] });
    }
  };

  const handleDeleteFaq = async (id: string) => {
    if (!window.confirm('Delete this FAQ entry permanently?')) return;
    const { error } = await (supabase.from as any)('support_faqs').delete().eq('id', id);
    if (error) toast.error(error.message);
    else {
      toast.success('FAQ deleted.');
      void qc.invalidateQueries({ queryKey: ['admin-support-faqs'] });
      void qc.invalidateQueries({ queryKey: ['support-public-content'] });
    }
  };

  const resetGuideForm = () => {
    setEditingGuideId(null);
    setGuideSlug('');
    setGuideHeading('');
    setGuideShortDesc('');
    setGuideCategory(GUIDE_CATEGORIES[0]!.key);
    setGuideBody('');
    setGuideSortOrder('10');
    setGuidePublished(true);
  };

  const handleSaveGuide = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!guideHeading.trim() || !guideBody.trim()) return;
    const slug =
      guideSlug.trim() ||
      guideHeading
        .toLowerCase()
        .replace(/[^a-z0-9]+/g, '-')
        .replace(/^-|-$/g, '');
    setSavingGuide(true);
    try {
      const payload = {
        slug,
        heading: guideHeading.trim(),
        short_description: guideShortDesc.trim(),
        category: guideCategory,
        body_content: guideBody.trim(),
        sort_order: Number(guideSortOrder) || 10,
        is_published: guidePublished,
        updated_at: new Date().toISOString(),
      };
      if (editingGuideId) {
        const { error } = await (supabase.from as any)('support_guides')
          .update(payload)
          .eq('id', editingGuideId);
        if (error) throw error;
        toast.success('Marketplace Guide updated.');
      } else {
        const { error } = await (supabase.from as any)('support_guides').insert(payload);
        if (error) throw error;
        toast.success('Marketplace Guide created.');
      }
      resetGuideForm();
      void qc.invalidateQueries({ queryKey: ['admin-support-guides'] });
      void qc.invalidateQueries({ queryKey: ['support-public-content'] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not save Guide');
    } finally {
      setSavingGuide(false);
    }
  };

  const handleToggleGuidePublish = async (g: any) => {
    const { error } = await (supabase.from as any)('support_guides')
      .update({ is_published: !g.is_published, updated_at: new Date().toISOString() })
      .eq('id', g.id);
    if (error) toast.error(error.message);
    else {
      toast.success(g.is_published ? 'Guide unpublished (archived).' : 'Guide published.');
      void qc.invalidateQueries({ queryKey: ['admin-support-guides'] });
      void qc.invalidateQueries({ queryKey: ['support-public-content'] });
    }
  };

  const handleMoveGuideOrder = async (g: any, delta: number) => {
    const nextOrder = Math.max(1, (Number(g.sort_order) || 10) + delta);
    const { error } = await (supabase.from as any)('support_guides')
      .update({ sort_order: nextOrder, updated_at: new Date().toISOString() })
      .eq('id', g.id);
    if (error) toast.error(error.message);
    else {
      void qc.invalidateQueries({ queryKey: ['admin-support-guides'] });
      void qc.invalidateQueries({ queryKey: ['support-public-content'] });
    }
  };

  const handleDeleteGuide = async (id: string) => {
    if (!window.confirm('Delete this Marketplace Guide permanently?')) return;
    const { error } = await (supabase.from as any)('support_guides').delete().eq('id', id);
    if (error) toast.error(error.message);
    else {
      toast.success('Guide deleted.');
      void qc.invalidateQueries({ queryKey: ['admin-support-guides'] });
      void qc.invalidateQueries({ queryKey: ['support-public-content'] });
    }
  };

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex gap-2">
          <Button
            type="button"
            size="sm"
            variant={cmsMode === 'faqs' ? 'default' : 'outline'}
            onClick={() => setCmsMode('faqs')}
          >
            <HelpCircle className="size-3.5" />
            <span>Manage FAQs ({faqs.length})</span>
          </Button>
          <Button
            type="button"
            size="sm"
            variant={cmsMode === 'guides' ? 'default' : 'outline'}
            onClick={() => setCmsMode('guides')}
          >
            <BookOpen className="size-3.5" />
            <span>Manage Marketplace Guides &amp; Policies ({guides.length})</span>
          </Button>
        </div>

        <Button
          type="button"
          size="sm"
          variant="secondary"
          onClick={() => setShowPreview((p) => !p)}
        >
          <Eye className="size-3.5" />
          <span>{showPreview ? 'Hide Live Editor Preview' : 'Show Live Editor Preview'}</span>
        </Button>
      </div>

      {cmsMode === 'faqs' ? (
        <div className="grid gap-6 md:grid-cols-12">
          {/* FAQ Form */}
          <form onSubmit={handleSaveFaq} className="space-y-3 rounded-xl border bg-card p-4 md:col-span-5 h-fit">
            <h3 className="font-display text-sm font-bold flex items-center gap-1.5">
              <Plus className="size-4 text-primary" />
              <span>{editingFaqId ? 'Edit FAQ Entry' : 'Create New FAQ Entry'}</span>
            </h3>
            <div className="space-y-1">
              <Label htmlFor="faq-cat">Category</Label>
              <select
                id="faq-cat"
                className={adminSelect + ' w-full'}
                value={faqCategory}
                onChange={(e) => setFaqCategory(e.target.value)}
              >
                {FAQ_CATEGORIES.map((c) => (
                  <option key={c.key} value={c.key}>
                    {c.label}
                  </option>
                ))}
              </select>
            </div>
            <div className="space-y-1">
              <Label htmlFor="faq-q">Question</Label>
              <Input
                id="faq-q"
                value={faqQuestion}
                onChange={(e) => setFaqQuestion(e.target.value)}
                placeholder="e.g. How do I verify my business?"
                required
              />
            </div>
            <div className="space-y-1">
              <Label htmlFor="faq-a">Answer</Label>
              <Textarea
                id="faq-a"
                rows={4}
                value={faqAnswer}
                onChange={(e) => setFaqAnswer(e.target.value)}
                placeholder="Clear, accurate answer..."
                required
              />
            </div>
            <div className="flex items-center justify-between gap-2">
              <div className="space-y-1">
                <Label htmlFor="faq-order">Sort Order</Label>
                <Input
                  id="faq-order"
                  type="number"
                  className="w-24"
                  value={faqSortOrder}
                  onChange={(e) => setFaqSortOrder(e.target.value)}
                />
              </div>
              <label className="flex items-center gap-1.5 text-xs font-semibold pt-4 cursor-pointer">
                <input
                  type="checkbox"
                  checked={faqPublished}
                  onChange={(e) => setFaqPublished(e.target.checked)}
                />
                <span>Published</span>
              </label>
            </div>

            {showPreview && (faqQuestion || faqAnswer) && (
              <div className="rounded-xl border bg-muted/30 p-3 text-xs space-y-1.5">
                <span className="text-[10px] font-bold uppercase text-primary">
                  Public Accordion Preview ({faqCategory})
                </span>
                <p className="font-display font-bold text-foreground">{faqQuestion || 'Question preview'}</p>
                <p className="text-muted-foreground whitespace-pre-line">{faqAnswer || 'Answer preview'}</p>
              </div>
            )}

            <div className="flex gap-2 pt-2">
              <Button type="submit" size="sm" disabled={savingFaq}>
                {savingFaq ? 'Saving…' : editingFaqId ? 'Update FAQ' : 'Add FAQ'}
              </Button>
              {editingFaqId && (
                <Button type="button" size="sm" variant="ghost" onClick={resetFaqForm}>
                  Cancel
                </Button>
              )}
            </div>
          </form>

          {/* FAQ List */}
          <div className="space-y-2 md:col-span-7 max-h-[600px] overflow-y-auto">
            {faqs.map((f: any) => (
              <div key={f.id} className="rounded-xl border bg-card p-3.5 text-xs space-y-1.5">
                <div className="flex items-center justify-between gap-2">
                  <div className="flex flex-wrap items-center gap-1.5">
                    <span className="rounded bg-secondary px-2 py-0.5 text-[10px] font-bold uppercase">
                      {f.category}
                    </span>
                    <span className="text-muted-foreground">Order: {f.sort_order}</span>
                    {!f.is_published && (
                      <span className="rounded bg-amber-500/15 px-1.5 py-0.5 text-[10px] font-bold text-amber-700">
                        Archived / Draft
                      </span>
                    )}
                  </div>
                  <div className="flex items-center gap-1">
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      className="size-7"
                      title="Move up"
                      onClick={() => void handleMoveFaqOrder(f, -5)}
                    >
                      <ArrowUp className="size-3.5" />
                    </Button>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      className="size-7"
                      title="Move down"
                      onClick={() => void handleMoveFaqOrder(f, 5)}
                    >
                      <ArrowDown className="size-3.5" />
                    </Button>
                    <Button
                      type="button"
                      size="sm"
                      variant="ghost"
                      className="h-7 px-2 text-[10px]"
                      onClick={() => void handleToggleFaqPublish(f)}
                    >
                      {f.is_published ? 'Unpublish' : 'Publish'}
                    </Button>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      className="size-7"
                      onClick={() => {
                        setEditingFaqId(f.id);
                        setFaqCategory(f.category);
                        setFaqQuestion(f.question);
                        setFaqAnswer(f.answer);
                        setFaqSortOrder(String(f.sort_order));
                        setFaqPublished(Boolean(f.is_published));
                      }}
                    >
                      <Pencil className="size-3.5" />
                    </Button>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      className="size-7 text-destructive"
                      onClick={() => void handleDeleteFaq(f.id)}
                    >
                      <Trash2 className="size-3.5" />
                    </Button>
                  </div>
                </div>
                <p className="font-bold text-foreground">{f.question}</p>
                <p className="text-muted-foreground line-clamp-2">{f.answer}</p>
              </div>
            ))}
          </div>
        </div>
      ) : (
        <div className="grid gap-6 md:grid-cols-12">
          {/* Guide Form */}
          <form onSubmit={handleSaveGuide} className="space-y-3 rounded-xl border bg-card p-4 md:col-span-5 h-fit">
            <h3 className="font-display text-sm font-bold flex items-center gap-1.5">
              <Plus className="size-4 text-primary" />
              <span>{editingGuideId ? 'Edit Marketplace Guide' : 'Create Marketplace Guide'}</span>
            </h3>
            <div className="space-y-1">
              <Label htmlFor="guide-cat">Category</Label>
              <select
                id="guide-cat"
                className={adminSelect + ' w-full'}
                value={guideCategory}
                onChange={(e) => setGuideCategory(e.target.value)}
              >
                {GUIDE_CATEGORIES.map((c) => (
                  <option key={c.key} value={c.key}>
                    {c.label}
                  </option>
                ))}
              </select>
            </div>
            <div className="space-y-1">
              <Label htmlFor="guide-heading">Heading</Label>
              <Input
                id="guide-heading"
                value={guideHeading}
                onChange={(e) => setGuideHeading(e.target.value)}
                placeholder="e.g. How to Create and Manage Your Showroom"
                required
              />
            </div>
            <div className="space-y-1">
              <Label htmlFor="guide-slug">URL Slug (auto-generated if blank)</Label>
              <Input
                id="guide-slug"
                value={guideSlug}
                onChange={(e) => setGuideSlug(e.target.value)}
                placeholder="creating-and-managing-your-showroom"
              />
            </div>
            <div className="space-y-1">
              <Label htmlFor="guide-short">Short Summary</Label>
              <Input
                id="guide-short"
                value={guideShortDesc}
                onChange={(e) => setGuideShortDesc(e.target.value)}
                placeholder="1–2 sentence overview..."
                required
              />
            </div>
            <div className="space-y-1">
              <Label htmlFor="guide-body">Full Article Content (separate paragraphs with blank line)</Label>
              <Textarea
                id="guide-body"
                rows={6}
                value={guideBody}
                onChange={(e) => setGuideBody(e.target.value)}
                placeholder="Step-by-step instructions..."
                required
              />
            </div>
            <div className="flex items-center justify-between gap-2">
              <div className="space-y-1">
                <Label htmlFor="guide-order">Sort Order</Label>
                <Input
                  id="guide-order"
                  type="number"
                  className="w-24"
                  value={guideSortOrder}
                  onChange={(e) => setGuideSortOrder(e.target.value)}
                />
              </div>
              <label className="flex items-center gap-1.5 text-xs font-semibold pt-4 cursor-pointer">
                <input
                  type="checkbox"
                  checked={guidePublished}
                  onChange={(e) => setGuidePublished(e.target.checked)}
                />
                <span>Published</span>
              </label>
            </div>

            {showPreview && (guideHeading || guideBody) && (
              <div className="rounded-xl border bg-muted/30 p-3 text-xs space-y-1.5">
                <span className="text-[10px] font-bold uppercase text-primary">
                  Public Guide Preview ({guideCategory})
                </span>
                <p className="font-display font-bold text-foreground">{guideHeading}</p>
                <p className="text-[11px] text-muted-foreground">{guideShortDesc}</p>
                <div className="border-t pt-2 whitespace-pre-line text-foreground">
                  {guideBody}
                </div>
              </div>
            )}

            <div className="flex gap-2 pt-2">
              <Button type="submit" size="sm" disabled={savingGuide}>
                {savingGuide ? 'Saving…' : editingGuideId ? 'Update Guide' : 'Add Guide'}
              </Button>
              {editingGuideId && (
                <Button type="button" size="sm" variant="ghost" onClick={resetGuideForm}>
                  Cancel
                </Button>
              )}
            </div>
          </form>

          {/* Guide List */}
          <div className="space-y-2 md:col-span-7 max-h-[600px] overflow-y-auto">
            {guides.map((g: any) => (
              <div key={g.id} className="rounded-xl border bg-card p-3.5 text-xs space-y-1.5">
                <div className="flex items-center justify-between gap-2">
                  <div className="flex flex-wrap items-center gap-1.5">
                    <span className="rounded bg-secondary px-2 py-0.5 text-[10px] font-bold uppercase">
                      {g.category}
                    </span>
                    <span className="text-muted-foreground">Order: {g.sort_order}</span>
                    {!g.is_published && (
                      <span className="rounded bg-amber-500/15 px-1.5 py-0.5 text-[10px] font-bold text-amber-700">
                        Archived / Draft
                      </span>
                    )}
                  </div>
                  <div className="flex items-center gap-1">
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      className="size-7"
                      title="Move up"
                      onClick={() => void handleMoveGuideOrder(g, -5)}
                    >
                      <ArrowUp className="size-3.5" />
                    </Button>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      className="size-7"
                      title="Move down"
                      onClick={() => void handleMoveGuideOrder(g, 5)}
                    >
                      <ArrowDown className="size-3.5" />
                    </Button>
                    <Button
                      type="button"
                      size="sm"
                      variant="ghost"
                      className="h-7 px-2 text-[10px]"
                      onClick={() => void handleToggleGuidePublish(g)}
                    >
                      {g.is_published ? 'Unpublish' : 'Publish'}
                    </Button>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      className="size-7"
                      onClick={() => {
                        setEditingGuideId(g.id);
                        setGuideSlug(g.slug);
                        setGuideHeading(g.heading);
                        setGuideShortDesc(g.short_description);
                        setGuideCategory(g.category);
                        setGuideBody(g.body_content);
                        setGuideSortOrder(String(g.sort_order));
                        setGuidePublished(Boolean(g.is_published));
                      }}
                    >
                      <Pencil className="size-3.5" />
                    </Button>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      className="size-7 text-destructive"
                      onClick={() => void handleDeleteGuide(g.id)}
                    >
                      <Trash2 className="size-3.5" />
                    </Button>
                  </div>
                </div>
                <p className="font-bold text-foreground">{g.heading}</p>
                <p className="text-muted-foreground">{g.short_description}</p>
              </div>
            ))}
          </div>
        </div>
      )}
    </div>
  );
}
