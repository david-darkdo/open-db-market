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
import { createPushCampaignFn, getPushCampaignReportsFn, listPushCampaignTaxonomyFn, previewPushCampaignFn } from '@/lib/push.functions';

export const Route=createFileRoute('/admin/push')({
 head:()=>pageHead('Push Campaigns','Create and dispatch targeted Zitro Market push campaigns.',{noindex:true}),
 component:PushCampaignPage,
});

function PushCampaignPage(){
 const {data:taxonomy}=useQuery({queryKey:['push-campaign-taxonomy'],queryFn:()=>listPushCampaignTaxonomyFn()});
 const {data:reports=[]}=useQuery({queryKey:['push-campaign-reports'],queryFn:()=>getPushCampaignReportsFn(),refetchInterval:30000});
 const [title,setTitle]=useState('');
 const [body,setBody]=useState('');
 const [destinationUrl,setDestinationUrl]=useState('/search');
 const [imageUrl,setImageUrl]=useState('');
 const [categoryId,setCategoryId]=useState('');
 const [nicheId,setNicheId]=useState('');
 const [city,setCity]=useState('');
 const [region,setRegion]=useState('');
 const [countryCode,setCountryCode]=useState('NG');
 const [accountType,setAccountType]=useState('');
 const [estimate,setEstimate]=useState<number|null>(null);
 const [busy,setBusy]=useState(false);
 const target={categoryId:categoryId||null,nicheId:nicheId||null,city:city||null,region:region||null,countryCode:countryCode||null,accountType:accountType||null};
 const preview=async()=>{
  setBusy(true);try{const result=await previewPushCampaignFn({data:target});setEstimate(result.audienceEstimate);toast.success('Audience estimate refreshed.')}catch(e){toast.error(e instanceof Error?e.message:'Could not preview audience.')}finally{setBusy(false);}
 };
 const dispatch=async()=>{
  if(!title.trim()||!body.trim()||!destinationUrl.trim()){toast.error('Title, message and destination are required.');return;}
  if(!confirm('Confirm dispatch of this campaign to '+(estimate??'the selected')+' opted-in audience members?'))return;
  setBusy(true);try{const result=await createPushCampaignFn({data:{title,body,destinationUrl,imageUrl:imageUrl||null,...target,confirm:true}});toast.success('Campaign queued for controlled dispatch. ID: '+result.id);setTitle('');setBody('');setEstimate(null);}catch(e){toast.error(e instanceof Error?e.message:'Could not create campaign.')}finally{setBusy(false);}
 };
 return <main className="space-y-6">
  <header><h1 className="font-display text-2xl font-extrabold">Push Campaigns</h1><p className="mt-1 text-sm text-muted-foreground">Manually target opted-in marketplace audiences. No promotional messages are sent without explicit confirmation.</p></header>
  <section className="rounded-2xl border bg-card p-5 space-y-4">
   <div className="flex items-center gap-2"><BellRing className="size-4 text-primary"/><h2 className="font-bold">Campaign content</h2></div>
   <div className="space-y-1"><Label>Campaign title (80 characters)</Label><Input maxLength={80} value={title} onChange={e=>setTitle(e.target.value)} placeholder="Affordable Security Doors Near You"/></div>
   <div className="space-y-1"><Label>Message (180 characters)</Label><Textarea maxLength={180} value={body} onChange={e=>setBody(e.target.value)} placeholder="Discover relevant offers from businesses closer to you."/></div>
   <div className="space-y-1"><Label>Destination URL</Label><Input value={destinationUrl} onChange={e=>setDestinationUrl(e.target.value)} placeholder="/search"/></div>
   <div className="space-y-1"><Label>Optional image URL</Label><Input value={imageUrl} onChange={e=>setImageUrl(e.target.value)} placeholder="https://..."/></div>
  </section>
  <section className="rounded-2xl border bg-card p-5 space-y-4">
   <div className="flex items-center gap-2"><MapPin className="size-4 text-primary"/><h2 className="font-bold">Audience targeting</h2></div>
   <p className="text-xs text-muted-foreground">Audience members must have enabled both push notifications and marketing messages. Location uses saved preferences and merchant/storefront locations only.</p>
   <div className="grid gap-3 sm:grid-cols-2">
    <div className="space-y-1"><Label>Account audience</Label><select className="h-10 w-full rounded-md border bg-background px-3 text-sm" value={accountType} onChange={e=>setAccountType(e.target.value)}><option value="">All account types</option><option value="buyer">Buyers</option><option value="product_seller">Product sellers</option><option value="service_provider">Service providers</option></select></div>
    <div className="space-y-1"><Label>Product category</Label><select className="h-10 w-full rounded-md border bg-background px-3 text-sm" value={categoryId} onChange={e=>setCategoryId(e.target.value)}><option value="">All categories</option>{taxonomy?.categories.map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></div>
    <div className="space-y-1"><Label>Business niche</Label><select className="h-10 w-full rounded-md border bg-background px-3 text-sm" value={nicheId} onChange={e=>setNicheId(e.target.value)}><option value="">All niches</option>{taxonomy?.niches.map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></div>
    <div className="space-y-1"><Label>City</Label><Input value={city} onChange={e=>setCity(e.target.value)} placeholder="Abuja"/></div>
    <div className="space-y-1"><Label>Region / State</Label><Input value={region} onChange={e=>setRegion(e.target.value)} placeholder="FCT"/></div>
    <div className="space-y-1"><Label>Country code</Label><Input value={countryCode} onChange={e=>setCountryCode(e.target.value.toUpperCase())} maxLength={3}/></div>
   </div>
   <div className="flex flex-wrap items-center gap-3">
    <Button type="button" variant="outline" disabled={busy} onClick={()=>void preview()}><Users className="mr-2 size-4"/>Preview audience</Button>
    {estimate!==null&&<span className="text-sm font-semibold text-primary">{estimate.toLocaleString()} eligible accounts</span>}
   </div>
   <Button type="button" disabled={busy||estimate===null||estimate===0} onClick={()=>void dispatch()}><Send className="mr-2 size-4"/>Confirm &amp; queue campaign</Button>
  </section>
  <section className="rounded-2xl border bg-card p-5 space-y-3"><h2 className="font-bold">Campaign delivery reports</h2>
   {reports.length===0?<p className="text-sm text-muted-foreground">No campaigns have been created yet.</p>:reports.map((item:any)=><div key={item.id} className="rounded-xl border p-3"><div className="flex flex-wrap items-center justify-between gap-2"><p className="text-sm font-semibold">{item.title}</p><span className="rounded-full bg-secondary px-2 py-1 text-[10px] font-bold uppercase">{item.status==='sent'?'Dispatch complete':item.status}</span></div><p className="mt-1 text-xs text-muted-foreground">Audience {item.audience_estimate??0} · Push-service accepted {item.sent??0} · Failed {item.failed??0} · Queued {item.queued??0} · Processing {item.processing??0} · Skipped {item.skipped??0}</p></div>)}
  </section>
 </main>;
}
