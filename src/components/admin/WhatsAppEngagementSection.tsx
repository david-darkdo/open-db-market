import { useMemo, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import type { SupabaseClient } from '@supabase/supabase-js';
import type { PublicReadDatabase } from '@/lib/production-db-types';
import { Stat } from '@/components/AdminUI';
import { Button } from '@/components/ui/button';
import { fmtDate } from '@/lib/admin';

type Payload = {
  metrics: { total_clicks: number; unique_visitors: number; product_inquiries: number; showroom_inquiries: number; cart_inquiries: number; sellers_contacted: number };
  contactChannels?: { metrics: { total_contact_clicks: number; whatsapp_clicks: number; telephone_clicks: number; unique_visitors: number; authenticated_customers: number; sellers_contacted: number }; activity: Array<{id:string;created_at:string;event_type:string;user_id:string|null;customer_email:string|null;customer_phone:string|null;entity_name:string;seller_name:string;entity_type:string;source_component:string;device_type:string;inquiry_ref:string;destination_number:string}>; has_more:boolean };
  products: Array<{ product_id: string; product_name: string; seller_name: string; clicks: number; unique_visitors: number; last_inquiry: string }>;
  sellers: Array<{ seller_id: string; seller_name: string; clicks: number; products_generating_inquiries: number; most_contacted_product: string | null; last_inquiry: string }>;
  activity: Array<{ id: string; created_at: string; user_id: string | null; entity_type: string; entity_name: string; seller_name: string; source_component: string; referrer_source: string; inquiry_ref: string; device_type: string }>;
  has_more: boolean;
};

export function WhatsAppEngagementSection() {
  // Reuse the authenticated client; only the migration-backed contract differs.
  const analyticsDb = supabase as unknown as SupabaseClient<PublicReadDatabase>;
  const [preset, setPreset] = useState('30');
  const [customStart, setCustomStart] = useState('');
  const [customEnd, setCustomEnd] = useState('');
  const [page, setPage] = useState(0);
  const [selectedProduct, setSelectedProduct] = useState<string | null>(null);
  const [productEventPage, setProductEventPage] = useState(0);
  const range = useMemo(() => {
    const end = new Date();
    const start = new Date(end);
    if (preset === 'custom' && customStart && customEnd) {
      return { start: new Date(customStart).toISOString(), end: new Date(customEnd + 'T23:59:59').toISOString() };
    }
    if (preset === '1') start.setHours(0, 0, 0, 0);
    else start.setDate(start.getDate() - Number(preset || 30));
    return { start: start.toISOString(), end: end.toISOString() };
  }, [preset, customStart, customEnd]);
  const { data, isLoading, error, refetch } = useQuery({
    queryKey: ['admin-whatsapp-engagement', range.start, range.end, page],
    queryFn: async () => {
      const { data, error } = await analyticsDb.rpc('admin_whatsapp_engagement_analytics', {
        p_start: range.start, p_end: range.end, p_limit: 25, p_offset: page * 25,
      });
      if (error) throw error;
      const { data: contactChannels, error: channelError } = await analyticsDb.rpc('admin_contact_channel_summary', { p_start: range.start, p_end: range.end, p_limit: 25, p_offset: page * 25 });
      if (channelError) throw channelError;
      return { ...(data as Payload), contactChannels: contactChannels as Payload['contactChannels'] };
    },
    staleTime: 30_000,
    enabled: preset !== 'custom' || Boolean(customStart && customEnd),
  });
  const productEvents = useQuery({
    queryKey: ['admin-whatsapp-product-events', selectedProduct, range.start, range.end, productEventPage],
    enabled: Boolean(selectedProduct),
    queryFn: async () => {
      const from = productEventPage * 20;
      const { data, error, count } = await analyticsDb.from('marketplace_events')
        .select('id,created_at,user_id,session_id,source_component,referrer_source,metadata', { count: 'exact' })
        .eq('event_type', 'whatsapp_inquiry').eq('entity_type', 'product').eq('entity_id', selectedProduct!)
        .gte('created_at', range.start).lt('created_at', range.end)
        .order('created_at', { ascending: false }).range(from, from + 19);
      if (error) throw error;
      return { rows: data ?? [], count: count ?? 0 };
    },
  });
  const m = data?.metrics;
  return <section className="space-y-4 rounded-2xl border bg-card p-4 md:p-5" aria-label="WhatsApp engagement analytics">
    <div className="flex flex-wrap items-center justify-between gap-3">
      <div><h2 className="font-display text-lg font-extrabold">WhatsApp Engagement</h2>
        <p className="text-xs text-muted-foreground">Buyer contact intent recorded by marketplace events. Clicks are not confirmed messages or sales.</p></div>
      <Button size="sm" variant="outline" onClick={() => void refetch()}>Refresh</Button>
    </div>
    <div className="flex flex-wrap items-center gap-2">
      {['1','7','30','60','90','120'].map(v => <Button key={v} size="sm" variant={preset===v?'default':'outline'} onClick={()=>{setPreset(v);setPage(0)}}>{v==='1'?'Today':`Last ${v} days`}</Button>)}
      <Button size="sm" variant={preset==='custom'?'default':'outline'} onClick={()=>setPreset('custom')}>Custom range</Button>
      {preset==='custom' && <><input aria-label="Start date" type="date" value={customStart} onChange={e=>{setCustomStart(e.target.value);setPage(0)}} className="h-9 rounded-md border bg-background px-2 text-xs"/><input aria-label="End date" type="date" value={customEnd} onChange={e=>{setCustomEnd(e.target.value);setPage(0)}} className="h-9 rounded-md border bg-background px-2 text-xs"/></>}
    </div>
    {error && <p role="alert" className="text-sm text-destructive">WhatsApp analytics could not load: {(error as Error).message}</p>}
    <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
      <Stat label="Total WhatsApp clicks" value={isLoading?undefined:m?.total_clicks}/>
      <Stat label="Unique visitors" value={isLoading?undefined:m?.unique_visitors}/>
      <Stat label="Product inquiries" value={isLoading?undefined:m?.product_inquiries}/>
      <Stat label="Showroom/profile" value={isLoading?undefined:m?.showroom_inquiries}/>
      <Stat label="Cart inquiries" value={isLoading?undefined:m?.cart_inquiries}/>
      <Stat label="Sellers contacted" value={isLoading?undefined:m?.sellers_contacted}/>
      <Stat label="WhatsApp clicks" value={isLoading?undefined:data?.contactChannels?.metrics.whatsapp_clicks}/>
      <Stat label="Telephone clicks" value={isLoading?undefined:data?.contactChannels?.metrics.telephone_clicks}/>
      <Stat label="Identified customers" value={isLoading?undefined:data?.contactChannels?.metrics.authenticated_customers}/>
    </div>
    <div className="grid gap-4 lg:grid-cols-2">
      <div className="overflow-x-auto rounded-xl border p-3"><h3 className="mb-2 text-sm font-bold">Top products</h3>
        <table className="w-full text-left text-xs"><thead><tr className="border-b text-muted-foreground"><th className="py-2">Product / Seller</th><th>Clicks</th><th>Unique</th><th>Last inquiry</th></tr></thead>
        <tbody className="divide-y">{(data?.products??[]).map(p=><tr key={p.product_id}><td className="py-2"><button type="button" className="text-left font-semibold text-primary hover:underline" onClick={()=>{setSelectedProduct(p.product_id);setProductEventPage(0)}}>{p.product_name??'Deleted product'} · View inquiries</button><div className="text-muted-foreground">{p.seller_name}</div></td><td>{p.clicks}</td><td>{p.unique_visitors}</td><td>{fmtDate(p.last_inquiry)}</td></tr>)}</tbody></table>
        {!data?.products?.length&&!isLoading&&<p className="py-5 text-center text-xs text-muted-foreground">No product inquiries in this period.</p>}
        {selectedProduct && <div className="mt-3 rounded-lg bg-muted/30 p-3">
          <div className="mb-2 flex items-center justify-between gap-2"><h4 className="text-xs font-bold">Selected product inquiry records</h4><Button size="sm" variant="ghost" onClick={()=>setSelectedProduct(null)}>Close</Button></div>
          {productEvents.error && <p role="alert" className="text-xs text-destructive">Could not load product inquiry records.</p>}
          <div className="space-y-2">{(productEvents.data?.rows??[]).map(e=><div key={e.id} className="flex flex-wrap justify-between gap-2 border-b pb-2 text-[11px]">
            <span>{fmtDate(e.created_at)} · {e.user_id?'Authenticated visitor':'Anonymous visitor'}</span>
            <span>{e.source_component||e.referrer_source||'—'} · {(e.metadata as any)?.device_type??'unknown'}</span>
            <span className="font-mono">{(e.metadata as any)?.inquiry_ref??'Historical event'}</span>
          </div>)}</div>
          {!productEvents.data?.rows?.length&&!productEvents.isLoading&&<p className="text-xs text-muted-foreground">No records for this product in the selected period.</p>}
          <div className="mt-2 flex items-center justify-between"><span className="text-[10px] text-muted-foreground">{productEvents.data?.count??0} matching records</span><div className="flex gap-2"><Button size="sm" variant="outline" disabled={productEventPage===0} onClick={()=>setProductEventPage(v=>v-1)}>Previous</Button><Button size="sm" variant="outline" disabled={(productEventPage+1)*20 >= (productEvents.data?.count??0)} onClick={()=>setProductEventPage(v=>v+1)}>Next</Button></div></div>
        </div>}
      </div>
      <div className="overflow-x-auto rounded-xl border p-3"><h3 className="mb-2 text-sm font-bold">Seller performance</h3>
        <table className="w-full text-left text-xs"><thead><tr className="border-b text-muted-foreground"><th className="py-2">Seller</th><th>Clicks</th><th>Products</th><th>Last inquiry</th></tr></thead>
        <tbody className="divide-y">{(data?.sellers??[]).map(s=><tr key={s.seller_id}><td className="py-2"><div className="font-semibold">{s.seller_name}</div><div className="text-muted-foreground">Top: {s.most_contacted_product??'—'}</div></td><td>{s.clicks}</td><td>{s.products_generating_inquiries}</td><td>{fmtDate(s.last_inquiry)}</td></tr>)}</tbody></table>
        {!data?.sellers?.length&&!isLoading&&<p className="py-5 text-center text-xs text-muted-foreground">No seller inquiries in this period.</p>}
      </div>
    </div>
    <div className="overflow-x-auto rounded-xl border p-3"><h3 className="mb-2 text-sm font-bold">Inquiry activity</h3>
      <table className="w-full min-w-[760px] text-left text-xs"><thead><tr className="border-b text-muted-foreground"><th className="py-2">Date</th><th>Visitor</th><th>Item / profile</th><th>Seller</th><th>Source</th><th>Device</th><th>Reference</th></tr></thead>
      <tbody className="divide-y">{(data?.contactChannels?.activity??[]).map(e=><tr key={e.id}><td className="py-2 whitespace-nowrap">{fmtDate(e.created_at)}</td><td>{e.customer_email || (e.user_id ? 'Signed-in customer' : 'Anonymous visitor')}{e.customer_phone ? <div className="text-muted-foreground">{e.customer_phone}</div> : null}</td><td>{e.entity_name} <span className="text-muted-foreground">({e.entity_type})</span></td><td>{e.seller_name}</td><td>{e.event_type==='telephone_inquiry'?'Telephone':'WhatsApp'}{e.destination_number ? <div className="text-muted-foreground">{e.destination_number}</div> : null}</td><td>{e.source_component||'—'} · {e.device_type}</td><td className="font-mono">{e.inquiry_ref||'Historical'}</td></tr>)}</tbody></table>
      {!data?.contactChannels?.activity?.length&&!isLoading&&<p className="py-5 text-center text-xs text-muted-foreground">No inquiry events in this period.</p>}
      <div className="mt-3 flex items-center justify-between"><span className="text-xs text-muted-foreground">Page {page+1} · 25 records per page</span><div className="flex gap-2"><Button size="sm" variant="outline" disabled={page===0} onClick={()=>setPage(p=>p-1)}>Previous</Button><Button size="sm" variant="outline" disabled={!data?.contactChannels?.has_more} onClick={()=>setPage(p=>p+1)}>Next</Button></div></div>
    </div>
  </section>;
}
