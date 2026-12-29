import { useEffect, useState } from 'react';
import { useMutation, useQuery } from '@tanstack/react-query';
import {
  BookOpen,
  CheckCircle2,
  Eye,
  History,
  RotateCcw,
  Save,
  Sliders,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import {
  fetchAdminCsLifecycleConfig,
  fetchCsGuides,
  friendlyCsError,
  previewAdminCsConfigImpact,
  rollbackAdminCsLifecycleConfig,
  saveAdminCsGuide,
  saveAdminCsLifecycleConfig,
  type AdminCsLifecycleConfigBundle,
  type CsLifecycleConfig,
} from '@/lib/customer-service';

interface Props {
  onMutated: () => void;
}

export function AdminCsLifecycleConfigPanel({ onMutated }: Props) {
  const { data: bundle, isLoading, refetch } = useQuery({
    queryKey: ['admin-cs-lifecycle-config'],
    queryFn: fetchAdminCsLifecycleConfig,
  });

  const { data: guides = [], refetch: refetchGuides } = useQuery({
    queryKey: ['cs-internal-guides'],
    queryFn: fetchCsGuides,
  });

  const [config, setConfig] = useState<CsLifecycleConfig | null>(null);
  const [stages, setStages] = useState<AdminCsLifecycleConfigBundle['stages']>([]);
  const [groups, setGroups] = useState<AdminCsLifecycleConfigBundle['groups']>([]);
  const [reason, setReason] = useState('');
  const [previewResult, setPreviewResult] = useState<{
    current_counts: Record<string, number>;
    projected_counts: Record<string, number>;
    changes_count: number;
    sample_moves: Array<{ business_owner_id: string; label: string; from_stage: string; to_stage: string }>;
  } | null>(null);

  // Guide article form
  const [guideId, setGuideId] = useState<string | null>(null);
  const [guideTitle, setGuideTitle] = useState('');
  const [guideCategory, setGuideCategory] = useState('workflow');
  const [guideSummary, setGuideSummary] = useState('');
  const [guideBody, setGuideBody] = useState('');
  const [guideOrder, setGuideOrder] = useState(10);

  useEffect(() => {
    if (!bundle) return;
    setConfig(structuredClone(bundle.config));
    setStages(structuredClone(bundle.stages));
    setGroups(structuredClone(bundle.groups));
  }, [bundle]);

  const previewMutation = useMutation({
    mutationFn: () => previewAdminCsConfigImpact(config!),
    onSuccess: (res) => {
      setPreviewResult(res);
      toast.success(`Preview complete: ${res.changes_count} account(s) would shift stage.`);
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const saveMutation = useMutation({
    mutationFn: () =>
      saveAdminCsLifecycleConfig({
        config: config!,
        stages,
        groups,
        reason: reason.trim() || 'Updated from Founder Command Center',
      }),
    onSuccess: (res) => {
      toast.success(
        `Saved lifecycle config v${res.settings_version} & re-evaluated all accounts cleanly.`,
      );
      setReason('');
      setPreviewResult(null);
      refetch();
      onMutated();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const rollbackMutation = useMutation({
    mutationFn: (auditId: string) =>
      rollbackAdminCsLifecycleConfig(auditId, 'Founder rollback from Command Center'),
    onSuccess: (res) => {
      toast.success(`Rolled back cleanly to config v${res.settings_version}.`);
      setPreviewResult(null);
      refetch();
      onMutated();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const saveGuideMutation = useMutation({
    mutationFn: () =>
      saveAdminCsGuide({
        id: guideId,
        category: guideCategory,
        title: guideTitle,
        summary: guideSummary,
        contentMd: guideBody,
        sortOrder: guideOrder,
        isPublished: true,
      }),
    onSuccess: () => {
      toast.success('Operational guide article saved.');
      setGuideId(null);
      setGuideTitle('');
      setGuideSummary('');
      setGuideBody('');
      refetchGuides();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  if (isLoading || !config || !bundle) {
    return (
      <div className="rounded-2xl border bg-card p-6 text-xs text-muted-foreground">
        Loading lifecycle configuration…
      </div>
    );
  }

  return (
    <div className="space-y-6">
      {/* ACTIVE VERSION BAR */}
      <div className="flex flex-wrap items-center justify-between gap-2 rounded-2xl border border-border bg-card p-4 text-xs">
        <div>
          <p className="flex items-center gap-2 font-extrabold text-foreground">
            <Sliders className="size-4 text-primary" />
            <span>Lifecycle Governance — Active Version v{bundle.settings_version}</span>
          </p>
          <p className="mt-0.5 text-muted-foreground">
            Last updated {new Date(bundle.updated_at).toLocaleString()} • {bundle.updated_reason}
          </p>
        </div>

        <div className="flex flex-wrap gap-2">
          <Button
            size="sm"
            variant="outline"
            disabled={previewMutation.isPending}
            onClick={() => previewMutation.mutate()}
          >
            <Eye className="size-3.5" /> {previewMutation.isPending ? 'Simulating…' : 'Preview Impact'}
          </Button>
          <Button size="sm" disabled={saveMutation.isPending} onClick={() => saveMutation.mutate()}>
            <Save className="size-3.5" /> {saveMutation.isPending ? 'Saving…' : 'Save & Re-evaluate'}
          </Button>
        </div>
      </div>

      {/* IMPACT PREVIEW PANEL */}
      {previewResult && (
        <section className="rounded-2xl border border-primary/40 bg-primary/5 p-4 text-xs">
          <div className="flex items-center justify-between">
            <p className="font-extrabold text-primary">
              <CheckCircle2 className="mr-1.5 inline size-4" />
              Simulation Preview: {previewResult.changes_count} seller(s) will change stage
            </p>
            <Button size="sm" variant="ghost" onClick={() => setPreviewResult(null)}>
              Dismiss
            </Button>
          </div>
          <div className="mt-3 grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-6">
            {stages.map((st) => {
              const cur = previewResult.current_counts?.[st.key] ?? 0;
              const proj = previewResult.projected_counts?.[st.key] ?? 0;
              return (
                <div key={st.key} className="rounded-xl border border-border bg-card p-2">
                  <p className="truncate font-bold text-foreground">{st.display_label}</p>
                  <p className="mt-1 text-muted-foreground">
                    {cur} → <strong className="text-foreground">{proj}</strong>
                  </p>
                </div>
              );
            })}
          </div>
          {previewResult.sample_moves.length > 0 && (
            <div className="mt-3 space-y-1">
              <p className="font-bold text-muted-foreground">Sample transitions:</p>
              {previewResult.sample_moves.slice(0, 6).map((m) => (
                <p key={m.business_owner_id} className="text-[11px] text-foreground">
                  {m.label}: {m.from_stage} → <strong>{m.to_stage}</strong>
                </p>
              ))}
            </div>
          )}
        </section>
      )}

      {/* STAGE THRESHOLDS GRID */}
      <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
        {/* Stage 1: Business Setup */}
        <section className="rounded-2xl border border-border bg-card p-4 text-xs">
          <h3 className="font-extrabold text-foreground">Stage 1: Business Setup Checklist</h3>
          <p className="mt-0.5 text-muted-foreground">Required fields before moving into Product Activation.</p>
          <div className="mt-3 grid grid-cols-2 gap-2">
            {(
              [
                ['require_display_name', 'Business Name'],
                ['require_avatar', 'Profile Photo / Logo'],
                ['require_cover', 'Cover Banner'],
                ['require_bio', 'Showroom Bio'],
                ['require_location', 'City / Location'],
                ['require_phone', 'Phone / WhatsApp'],
              ] as const
            ).map(([field, label]) => (
              <label key={field} className="flex items-center gap-2 rounded-lg bg-secondary/45 px-2.5 py-2">
                <input
                  type="checkbox"
                  checked={config.setup[field]}
                  onChange={(e) =>
                    setConfig({
                      ...config,
                      setup: { ...config.setup, [field]: e.target.checked },
                    })
                  }
                />
                <span>{label}</span>
              </label>
            ))}
          </div>
        </section>

        {/* Stage 2: Product Activation */}
        <section className="rounded-2xl border border-border bg-card p-4 text-xs">
          <h3 className="font-extrabold text-foreground">Stage 2: Product Activation Rules</h3>
          <div className="mt-3 grid grid-cols-2 gap-3">
            <div>
              <label className="mb-1 block font-semibold">Min Qualifying Products</label>
              <Input
                type="number"
                min={1}
                value={config.product_activation.min_qualifying_products}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    product_activation: {
                      ...config.product_activation,
                      min_qualifying_products: Math.max(1, Number(e.target.value) || 1),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
            <div>
              <label className="mb-1 block font-semibold">Min Qualifying Services</label>
              <Input
                type="number"
                min={1}
                value={config.product_activation.min_qualifying_services}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    product_activation: {
                      ...config.product_activation,
                      min_qualifying_services: Math.max(1, Number(e.target.value) || 1),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
          </div>
          <div className="mt-3 space-y-1.5">
            <label className="flex items-center gap-2">
              <input
                type="checkbox"
                checked={config.product_activation.count_sleeping_toward_readiness}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    product_activation: {
                      ...config.product_activation,
                      count_sleeping_toward_readiness: e.target.checked,
                    },
                  })
                }
              />
              <span>Count free-plan sleeping items toward activation &amp; catalogue readiness</span>
            </label>
            <label className="flex items-center gap-2">
              <input
                type="checkbox"
                checked={config.product_activation.require_media}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    product_activation: {
                      ...config.product_activation,
                      require_media: e.target.checked,
                    },
                  })
                }
              />
              <span>Require product photos for qualifying count</span>
            </label>
          </div>
        </section>

        {/* Stage 3–6 Thresholds */}
        <section className="rounded-2xl border border-border bg-card p-4 text-xs">
          <h3 className="font-extrabold text-foreground">
            Stages 3–6: Catalogue, Coin Wallet &amp; Visibility Thresholds
          </h3>
          <div className="mt-3 grid grid-cols-2 gap-3">
            <div>
              <label className="mb-1 block font-semibold">Product Catalogue Target</label>
              <Input
                type="number"
                min={1}
                value={config.catalogue_growth.default_product_target}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    catalogue_growth: {
                      ...config.catalogue_growth,
                      default_product_target: Math.max(1, Number(e.target.value) || 1),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
            <div>
              <label className="mb-1 block font-semibold">Service Catalogue Target</label>
              <Input
                type="number"
                min={1}
                value={config.catalogue_growth.default_service_target}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    catalogue_growth: {
                      ...config.catalogue_growth,
                      default_service_target: Math.max(1, Number(e.target.value) || 1),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
            <div>
              <label className="mb-1 block font-semibold">Min Recommended Wallet Coins</label>
              <Input
                type="number"
                min={1}
                value={config.wallet_promo.min_recommended_wallet_coins}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    wallet_promo: {
                      ...config.wallet_promo,
                      min_recommended_wallet_coins: Math.max(1, Number(e.target.value) || 1),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
            <div>
              <label className="mb-1 block font-semibold">Low Clicks Threshold (30d)</label>
              <Input
                type="number"
                min={1}
                value={config.visibility_promo.low_clicks_threshold_30d}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    visibility_promo: {
                      ...config.visibility_promo,
                      low_clicks_threshold_30d: Math.max(1, Number(e.target.value) || 1),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
            <div>
              <label className="mb-1 block font-semibold">Store Inactivity Days</label>
              <Input
                type="number"
                min={1}
                value={config.visibility_promo.inactivity_days}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    visibility_promo: {
                      ...config.visibility_promo,
                      inactivity_days: Math.max(1, Number(e.target.value) || 1),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
            <div>
              <label className="mb-1 block font-semibold">Retention Dormancy Check-in (d)</label>
              <Input
                type="number"
                min={1}
                value={config.growth_retention.dormancy_check_in_days}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    growth_retention: {
                      ...config.growth_retention,
                      dormancy_check_in_days: Math.max(1, Number(e.target.value) || 1),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
          </div>
        </section>

        {/* Attention & Notification Policy */}
        <section className="rounded-2xl border border-border bg-card p-4 text-xs">
          <h3 className="font-extrabold text-foreground">Attention Interval &amp; Notification Policy</h3>
          <div className="mt-3 grid grid-cols-2 gap-3">
            <div>
              <label className="mb-1 block font-semibold">Default Interval (Days)</label>
              <Input
                type="number"
                min={2}
                value={config.attention.default_interval_days}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    attention: {
                      ...config.attention,
                      default_interval_days: Math.max(2, Number(e.target.value) || 7),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
            <div>
              <label className="mb-1 block font-semibold">Due Soon Warning Day</label>
              <Input
                type="number"
                min={1}
                value={config.attention.due_soon_day}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    attention: {
                      ...config.attention,
                      due_soon_day: Math.max(1, Number(e.target.value) || 5),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
            <div>
              <label className="mb-1 block font-semibold">Overdue SLA Day</label>
              <Input
                type="number"
                min={2}
                value={config.attention.overdue_day}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    attention: {
                      ...config.attention,
                      overdue_day: Math.max(2, Number(e.target.value) || 7),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
            <div>
              <label className="mb-1 block font-semibold">Alert Cooldown (Hours)</label>
              <Input
                type="number"
                min={1}
                value={config.attention.notification_cooldown_hours}
                onChange={(e) =>
                  setConfig({
                    ...config,
                    attention: {
                      ...config.attention,
                      notification_cooldown_hours: Math.max(1, Number(e.target.value) || 24),
                    },
                  })
                }
                className="h-9 text-xs"
              />
            </div>
          </div>
          <label className="mt-3 flex items-center gap-2">
            <input
              type="checkbox"
              checked={config.attention.include_non_sellers_in_stage_queues}
              onChange={(e) =>
                setConfig({
                  ...config,
                  attention: {
                    ...config.attention,
                    include_non_sellers_in_stage_queues: e.target.checked,
                  },
                })
              }
            />
            <span>Show non-seller customer accounts in stage queues (normally under Support Desk)</span>
          </label>
        </section>
      </div>

      {/* STAGE DISPLAY NAMES & REASON FOR CHANGE */}
      <section className="rounded-2xl border border-border bg-card p-4 text-xs">
        <h3 className="font-extrabold text-foreground">Stage Pill Names &amp; Visibility</h3>
        <div className="mt-3 grid grid-cols-1 gap-2.5 sm:grid-cols-2 lg:grid-cols-3">
          {stages.map((st, idx) => (
            <div key={st.key} className="rounded-xl border border-border/70 bg-secondary/35 p-2.5">
              <div className="flex items-center justify-between text-[10px] text-muted-foreground">
                <span>Key: {st.key}</span>
                <label className="flex items-center gap-1">
                  <input
                    type="checkbox"
                    checked={st.is_visible}
                    onChange={(e) => {
                      const next = [...stages];
                      next[idx] = { ...st, is_visible: e.target.checked };
                      setStages(next);
                    }}
                  />
                  Visible
                </label>
              </div>
              <Input
                value={st.display_label}
                onChange={(e) => {
                  const next = [...stages];
                  next[idx] = { ...st, display_label: e.target.value };
                  setStages(next);
                }}
                className="mt-1.5 h-8 text-xs font-bold"
              />
            </div>
          ))}
        </div>

        <div className="mt-4 flex flex-wrap items-center gap-2">
          <Input
            placeholder="Reason for this lifecycle configuration update (logged to immutable audit)…"
            value={reason}
            onChange={(e) => setReason(e.target.value)}
            className="min-w-[240px] flex-1 text-xs"
          />
          <Button variant="outline" size="sm" onClick={() => previewMutation.mutate()}>
            Preview Impact
          </Button>
          <Button size="sm" onClick={() => saveMutation.mutate()}>
            Save &amp; Apply Changes
          </Button>
        </div>
      </section>

      {/* CONFIG AUDIT HISTORY & ROLLBACK */}
      <section className="rounded-2xl border border-border bg-card p-4 text-xs">
        <h3 className="mb-3 flex items-center gap-1.5 font-extrabold text-foreground">
          <History className="size-4 text-primary" /> Configuration Change Audit &amp; Rollback
        </h3>
        <div className="space-y-2">
          {bundle.audit_logs.map((log) => (
            <div
              key={log.id}
              className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-border/70 bg-secondary/35 p-2.5"
            >
              <div>
                <p className="font-bold text-foreground">
                  v{log.settings_version} • {log.change_type} by {log.actor_name}
                </p>
                <p className="text-[11px] text-muted-foreground">
                  {log.reason} • {new Date(log.created_at).toLocaleString()}
                </p>
              </div>
              {Object.keys(log.previous_snapshot ?? {}).length > 0 && (
                <Button
                  size="sm"
                  variant="outline"
                  disabled={rollbackMutation.isPending}
                  onClick={() => rollbackMutation.mutate(log.id)}
                >
                  <RotateCcw className="size-3" /> Restore Before This
                </Button>
              )}
            </div>
          ))}
        </div>
      </section>

      {/* OPERATIONAL GUIDE EDITOR */}
      <section className="rounded-2xl border border-border bg-card p-4 text-xs">
        <h3 className="mb-3 flex items-center gap-1.5 font-extrabold text-foreground">
          <BookOpen className="size-4 text-primary" /> Representative Handbook / Settings &amp; Guide Articles
        </h3>
        <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
          <div className="space-y-2">
            {guides.map((g) => (
              <div
                key={g.id}
                className="flex items-center justify-between gap-2 rounded-xl border border-border/70 bg-secondary/35 p-2.5"
              >
                <div className="min-w-0">
                  <p className="truncate font-bold text-foreground">{g.title}</p>
                  <p className="truncate text-[11px] text-muted-foreground">
                    {g.category} • Order {g.sort_order}
                  </p>
                </div>
                <Button
                  size="sm"
                  variant="outline"
                  onClick={() => {
                    setGuideId(g.id);
                    setGuideTitle(g.title);
                    setGuideCategory(g.category);
                    setGuideSummary(g.summary);
                    setGuideBody(g.content_md);
                    setGuideOrder(g.sort_order);
                  }}
                >
                  Edit
                </Button>
              </div>
            ))}
          </div>

          <div className="space-y-2 rounded-xl border border-border bg-secondary/30 p-3">
            <p className="font-bold text-foreground">
              {guideId ? 'Edit Guide Article' : 'Publish New Guide Article'}
            </p>
            <Input
              placeholder="Article title"
              value={guideTitle}
              onChange={(e) => setGuideTitle(e.target.value)}
              className="text-xs"
            />
            <div className="grid grid-cols-2 gap-2">
              <select
                value={guideCategory}
                onChange={(e) => setGuideCategory(e.target.value)}
                className="h-9 rounded-md border border-input bg-background px-2 text-xs"
              >
                <option value="lifecycle">Lifecycle</option>
                <option value="statuses">Statuses &amp; Timing</option>
                <option value="coin_economy">Zitro Coins &amp; Sleeping Stock</option>
                <option value="communication">Interaction Discipline</option>
                <option value="territory">Territory &amp; Oversight</option>
                <option value="escalation">Support &amp; Escalations</option>
                <option value="workflow">General Workflow</option>
              </select>
              <Input
                type="number"
                value={guideOrder}
                onChange={(e) => setGuideOrder(Number(e.target.value) || 10)}
                placeholder="Sort order"
                className="text-xs"
              />
            </div>
            <Input
              placeholder="One-line summary"
              value={guideSummary}
              onChange={(e) => setGuideSummary(e.target.value)}
              className="text-xs"
            />
            <Textarea
              rows={5}
              placeholder="Write practical guidance shown to CS representatives under Settings & Guide…"
              value={guideBody}
              onChange={(e) => setGuideBody(e.target.value)}
              className="text-xs"
            />
            <div className="flex justify-end gap-2">
              {guideId && (
                <Button
                  size="sm"
                  variant="ghost"
                  onClick={() => {
                    setGuideId(null);
                    setGuideTitle('');
                    setGuideSummary('');
                    setGuideBody('');
                  }}
                >
                  New Article
                </Button>
              )}
              <Button
                size="sm"
                disabled={!guideTitle.trim() || !guideBody.trim() || saveGuideMutation.isPending}
                onClick={() => saveGuideMutation.mutate()}
              >
                Save Article
              </Button>
            </div>
          </div>
        </div>
      </section>
    </div>
  );
}
