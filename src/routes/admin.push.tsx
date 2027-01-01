import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { BellRing, MapPin, Send, Users } from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Textarea } from '@/components/ui/textarea';
import { pageHead } from '@/lib/seo';
import { GeoCampaignTargetSelector, type GeoCampaignTarget } from '@/components/GeoCampaignTargetSelector';
import { createPushCampaignFn, getPushCampaignReportsFn, getPushSystemOverviewFn, listPushCampaignTaxonomyFn, previewPushCampaignFn } from '@/lib/push.functions';

export const Route=createFileRoute('/admin/push')({
 head:()=>pageHead('Push Campaigns','Create and dispatch targeted Zitro Market push campaigns.',{noindex:true}),
 component:PushCampaignPage,
});

function PushCampaignPage(){
 const {data:taxonomy}=useQuery({queryKey:['push-campaign-taxonomy'],queryFn:()=>listPushCampaignTaxonomyFn()});
 const {data:reports=[]}=useQuery({queryKey:['push-campaign-reports'],queryFn:()=>getPushCampaignReportsFn(),refetchInterval:30000});
 const {data:systemOverview}=useQuery({queryKey:['push-system-overview'],queryFn:()=>getPushSystemOverviewFn(),refetchInterval:30000});
 const [title,setTitle]=useState('');
 const [body,setBody]=useState('');
 const [destinationUrl,setDestinationUrl]=useState('/search');
 const [imageUrl,setImageUrl]=useState('');
 const [campaignKind,setCampaignKind]=useState<'announcement'|'promotional'>('promotional');
 const [categoryId,setCategoryId]=useState('');
 const [nicheId,setNicheId]=useState('');
 const [geoTarget,setGeoTarget]=useState<GeoCampaignTarget>({countryCode:'',regionId:'',regionName:'',cityId:'',cityName:'',localityId:'',localityName:'',latitude:null,longitude:null,radiusKm:null});
 const [accountType,setAccountType]=useState('');
 const [estimate,setEstimate]=useState<number|null>(null);
 const [previewFor,setPreviewFor]=useState<string|null>(null);
 const [busy,setBusy]=useState(false);
 const target={campaignKind,categoryId:categoryId||null,nicheId:nicheId||null,city:geoTarget.cityName||null,region:geoTarget.regionName||null,countryCode:geoTarget.countryCode||null,accountType:accountType||null,regionId:geoTarget.regionId||null,cityId:geoTarget.cityId||null,localityId:geoTarget.localityId||null,latitude:geoTarget.latitude,longitude:geoTarget.longitude,radiusKm:geoTarget.radiusKm};
 const targetKey=JSON.stringify(target);
 const preview=async()=>{
  setBusy(true);setEstimate(null);setPreviewFor(null);
  try{const result=await previewPushCampaignFn({data:target});setEstimate(result.audienceEstimate);setPreviewFor(targetKey);toast.success('Audience estimate refreshed.')}catch(e){toast.error(e instanceof Error?e.message:'Could not preview audience.')}finally{setBusy(false);}
 };
 const dispatch=async()=>{
  if(estimate===null||previewFor!==targetKey){toast.error('Audience filters changed. Preview the current audience before publishing.');return;}
  if(!title.trim()||!body.trim()||!destinationUrl.trim()){toast.error('Title, message and destination are required.');return;}
  if(!confirm('Confirm dispatch of this campaign to '+(estimate??'the selected')+' opted-in audience members?'))return;
  setBusy(true);try{const result=await createPushCampaignFn({data:{title,body,destinationUrl,imageUrl:imageUrl||null,...target,confirm:true}});toast.success('Campaign queued for controlled dispatch. ID: '+result.id);setTitle('');setBody('');setEstimate(null);setGeoTarget({countryCode:'',regionId:'',regionName:'',cityId:'',cityName:'',localityId:'',localityName:'',latitude:null,longitude:null,radiusKm:null});}catch(e){toast.error(e instanceof Error?e.message:'Could not create campaign.')}finally{setBusy(false);}
 };
 return <main className="space-y-6">
  <header><h1 className="font-display text-2xl font-extrabold">Push Campaigns</h1><p className="mt-1 text-sm text-muted-foreground">Create platform announcements or promotional campaigns. Promotional campaigns require explicit marketing consent and confirmation.</p></header>
  {systemOverview && <section className="rounded-2xl border bg-card p-5 space-y-4">
   <div className="flex items-center justify-between gap-2"><h2 className="font-bold">Live notification system health</h2><span className="text-[10px] text-muted-foreground">Refreshes every 30 seconds · database-backed</span></div>
   <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
    {[
     ['Registered accounts',systemOverview.accounts],
     ['Accounts without notification settings',systemOverview.accounts_missing_notification_preferences],
     ['Marketing opt-ins',systemOverview.marketing_opt_ins],
     ['Push opt-ins',systemOverview.push_opt_ins],
     ['Marketing + push opt-ins',systemOverview.marketing_and_push_opt_ins],
     ['Users with active devices',systemOverview.users_with_active_devices],
     ['Eligible campaign audience',systemOverview.campaign_eligible_users],
     ['Registered devices',systemOverview.registered_devices],
     ['Active devices',systemOverview.active_devices],
     ['Users without devices',systemOverview.users_without_active_devices],
     ['Notification records',systemOverview.notification_records],
     ['New accounts · 30d',systemOverview.new_accounts_30d],
     ['Welcome notifications',systemOverview.welcome_notifications],
     ['Welcome pushes accepted',systemOverview.welcome_push_accepted],
     ['Delivery failures',systemOverview.delivery_failures],
     ['Expired subscriptions',systemOverview.expired_subscriptions],
     ['Campaigns',systemOverview.campaigns],
     ['Campaign recipients',systemOverview.campaign_recipients],
    ].map(([label,value]:any)=><div key={label} className="rounded-xl border bg-background/60 p-3"><p className="text-[10px] text-muted-foreground">{label}</p><p className="mt-1 text-xl font-extrabold">{Number(value||0).toLocaleString()}</p></div>)}
   </div>
   <div className="grid gap-3 sm:grid-cols-2">
    <div className="rounded-xl border p-3"><p className="mb-2 text-xs font-bold">Device platforms</p>{(systemOverview.device_platforms||[]).map((x:any)=><p key={x.platform} className="flex justify-between text-xs"><span>{x.platform}</span><b>{x.devices}</b></p>)}</div>
    <div className="rounded-xl border p-3"><p className="mb-2 text-xs font-bold">Browsers</p>{(systemOverview.device_browsers||[]).map((x:any)=><p key={x.browser} className="flex justify-between text-xs"><span>{x.browser}</span><b>{x.devices}</b></p>)}</div>
   </div>
   <div className="rounded-xl border p-3">
    <p className="mb-2 text-xs font-bold">Most recently seen devices · endpoint keys hidden</p>
    <div className="space-y-2">
     {(systemOverview.recent_devices||[]).slice(0,12).map((device:any)=><div key={device.id} className="flex items-center justify-between gap-3 border-b pb-2 last:border-0">
      <div className="min-w-0"><p className="truncate text-xs font-semibold">{device.device_label||'Browser device'} · {device.platform||'Unknown'} / {device.browser||'Unknown'}</p><p className="truncate text-[10px] text-muted-foreground">User {String(device.user_id).slice(0,8)}… · Last seen {device.last_seen_at?new Date(device.last_seen_at).toLocaleString():'Unknown'}</p></div>
      <span className={device.is_active?'text-[10px] font-bold text-emerald-600':'text-[10px] font-bold text-muted-foreground'}>{device.is_active?'Active':'Inactive'}</span>
     </div>)}
     {(!systemOverview.recent_devices||systemOverview.recent_devices.length===0)&&<p className="text-xs text-muted-foreground">No registered devices yet.</p>}
    </div>
   </div>
   <div className="grid gap-3 sm:grid-cols-2">
    <div className="rounded-xl border p-3"><p className="mb-2 text-xs font-bold">Outbox status</p>{Object.entries(systemOverview.outbox_by_status||{}).map(([k,v]:any)=><p key={k} className="flex justify-between text-xs"><span>{k}</span><b>{v}</b></p>)}</div>
    <div className="rounded-xl border p-3"><p className="mb-2 text-xs font-bold">Delivery status</p>{Object.entries(systemOverview.delivery_by_status||{}).map(([k,v]:any)=><p key={k} className="flex justify-between text-xs"><span>{k}</span><b>{v}</b></p>)}</div>
   </div>
   <p className="text-[11px] text-muted-foreground">Google signups · 30d: {systemOverview.google_signups_30d||0} · Email/password signups · 30d: {systemOverview.email_signups_30d||0} · Welcome push failures: {systemOverview.welcome_push_failed||0}. A push-service acceptance is not proof of OS display.</p>
  </section>}
  <section className="rounded-2xl border bg-card p-5 space-y-4">
   <div className="flex items-center gap-2"><BellRing className="size-4 text-primary"/><h2 className="font-bold">Campaign content</h2></div>
   <div className="space-y-1"><Label>Message purpose</Label><select className="h-10 w-full rounded-md border bg-background px-3 text-sm" value={campaignKind} onChange={e=>setCampaignKind(e.target.value as 'announcement'|'promotional')}><option value="announcement">Platform announcement</option><option value="promotional">Promotional marketing</option></select><p className="text-xs text-muted-foreground">Platform announcements reach active registered devices. Promotional marketing requires the recipient’s separate marketing consent.</p></div>
   <div className="space-y-1"><Label>Campaign title (80 characters)</Label><Input maxLength={80} value={title} onChange={e=>setTitle(e.target.value)} placeholder="Affordable Security Doors Near You"/></div>
   <div className="space-y-1"><Label>Message (180 characters)</Label><Textarea maxLength={180} value={body} onChange={e=>setBody(e.target.value)} placeholder="Discover relevant offers from businesses closer to you."/></div>
   <div className="space-y-1"><Label>Destination URL</Label><Input value={destinationUrl} onChange={e=>setDestinationUrl(e.target.value)} placeholder="/search"/></div>
   <div className="space-y-1"><Label>Optional image URL</Label><Input value={imageUrl} onChange={e=>setImageUrl(e.target.value)} placeholder="https://..."/></div>
  </section>
  <section className="rounded-2xl border bg-card p-5 space-y-4">
   <div className="flex items-center gap-2"><MapPin className="size-4 text-primary"/><h2 className="font-bold">Audience targeting</h2></div>
   <p className="text-xs text-muted-foreground">There are {Number(systemOverview?.accounts||0).toLocaleString()} registered accounts in Zitro Market. “All” means no account/category/location targeting filter; announcements target active registered devices; promotional campaigns additionally require explicit marketing consent. Both respect the 24-hour promotional frequency limit. Location uses canonical country, administrative division, city and locality IDs. Radius matching uses opted-in precise user coordinates or seller operating-location coordinates; it never bypasses marketing consent or push eligibility.</p>
   <div className="grid gap-3 sm:grid-cols-2">
    <div className="space-y-1"><Label>Account audience</Label><select className="h-10 w-full rounded-md border bg-background px-3 text-sm" value={accountType} onChange={e=>setAccountType(e.target.value)}><option value="">All account types</option><option value="buyer">Buyers</option><option value="product_seller">Product sellers</option><option value="service_provider">Service providers</option></select></div>
    <div className="space-y-1"><Label>Product category</Label><select className="h-10 w-full rounded-md border bg-background px-3 text-sm" value={categoryId} onChange={e=>setCategoryId(e.target.value)}><option value="">All categories</option>{taxonomy?.categories.map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></div>
    <div className="space-y-1"><Label>Business niche</Label><select className="h-10 w-full rounded-md border bg-background px-3 text-sm" value={nicheId} onChange={e=>setNicheId(e.target.value)}><option value="">All niches</option>{taxonomy?.niches.map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></div>
    <div className="sm:col-span-2"><GeoCampaignTargetSelector value={geoTarget} onChange={setGeoTarget}/></div>
   </div>
   <div className="flex flex-wrap items-center gap-3">
    <Button type="button" variant="outline" disabled={busy} onClick={()=>void preview()}><Users className="mr-2 size-4"/>Preview audience</Button>
    {estimate!==null&&previewFor===targetKey&&<div className="space-y-1"><span className="text-sm font-semibold text-primary">{estimate.toLocaleString()} eligible recipients</span>{estimate===0&&<p role="status" className="max-w-xl text-xs text-amber-700 dark:text-amber-400">There are {Number(systemOverview?.accounts||0).toLocaleString()} registered accounts, but none currently meet campaign eligibility. Platform announcements need an active registered device. Promotional campaigns additionally require explicit Marketing consent and the 24-hour frequency limit. “All” removes targeting filters; it does not override these requirements. Users can opt in under Settings → Phone &amp; Device Notifications.</p>}</div>}
    {estimate!==null&&previewFor!==targetKey&&<p role="status" className="text-xs text-amber-700 dark:text-amber-400">Audience filters changed. Preview again before publishing.</p>}
   </div>
   <Button type="button" disabled={busy||estimate===null||estimate===0||previewFor!==targetKey} onClick={()=>void dispatch()}><Send className="mr-2 size-4"/>Confirm &amp; queue campaign</Button>
  </section>
  <section className="rounded-2xl border bg-card p-5 space-y-3"><h2 className="font-bold">Campaign delivery reports</h2>
   {reports.length===0?<p className="text-sm text-muted-foreground">No campaigns have been created yet.</p>:reports.map((item:any)=><div key={item.id} className="rounded-xl border p-3"><div className="flex flex-wrap items-center justify-between gap-2"><p className="text-sm font-semibold">{item.title}</p><span className="rounded-full bg-secondary px-2 py-1 text-[10px] font-bold uppercase">{item.status==='sent'?'Dispatch complete':item.status}</span></div><p className="mt-1 text-xs text-muted-foreground">Audience {item.audience_estimate??0} · Push-service accepted {item.sent??0} · Failed {item.failed??0} · Queued {item.queued??0} · Processing {item.processing??0} · Skipped {item.skipped??0}</p></div>)}
  </section>
 </main>;
}
