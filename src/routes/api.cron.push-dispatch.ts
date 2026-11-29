import { createFileRoute } from '@tanstack/react-router';
import { sendWebPush } from '@/lib/web-push.server';

// Keep the small monochrome badge aligned with public/sw.js and the PWA manifest.
// The PWA/browser owns the single application identity icon; payloads must not add a second logo.
const NOTIFICATION_BADGE = '/notification-icon-v2.png';

function safeNotificationBody(notification: any) {
 const body = String(notification.body || '').replace(/\\s+/g, ' ').trim();
 if (body) return body.slice(0, 180);
 if (notification.is_mandatory) return 'An important account or security notice is available. Tap to review.';
 if (notification.type === 'push_test') return 'Your device is registered for Zitro Market push notifications.';
 if (notification.type === 'listing_comment') return 'Someone commented on your listing. Tap to respond.';
 if (notification.type === 'comment_reply') return 'Someone replied to your comment. Tap to view the discussion.';
 if (notification.type?.includes('gift')) return 'You received a Coin gift on Zitro Market.';
 if (notification.type === 'service_request') return 'A customer has requested your service. Tap to review.';
 if (notification.type?.startsWith('referral')) return 'You have a referral or reward update. Tap to review.';
 if (notification.type === 'subscription') return 'Your business subscription has an update. Tap to review.';
 if (notification.type === 'moderation') return 'There is an update about your listing or account. Tap to review.';
 return 'You have a new update on Zitro Market. Tap to review.';
}

const json = (data: unknown, status = 200) => new Response(JSON.stringify(data), {
 status, headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
});

async function handlePushDispatch(request: Request): Promise<Response> {
 const cronSecret=(process.env['CRON_SECRET']||'').trim();
 const eventSecret=(process.env['PUSH_EVENT_SECRET']||'').trim();
 const auth=request.headers.get('authorization')||'';
 const isCron=!!cronSecret && (auth===`Bearer ${cronSecret}` || request.headers.get('x-cron-secret')===cronSecret);
 const isEvent=!!eventSecret && auth===`Bearer ${eventSecret}` && request.headers.get('x-push-event')==='supabase-outbox';
 if(!isCron && !isEvent) return json({success:false,error:'Unauthorized'},401);
 const url=process.env['SUPABASE_URL']||process.env['VITE_SUPABASE_URL'];
 const serviceKey=process.env['SUPABASE_SERVICE_ROLE_KEY'];
 if(!url||!serviceKey) return json({success:false,error:'Supabase service credentials are not configured'},503);
 if(!process.env['VAPID_PUBLIC_KEY']||!process.env['VAPID_PRIVATE_KEY']) return json({success:false,error:'VAPID keys are not configured'},503);
 const {createClient}=await import('@supabase/supabase-js');
 const sb=createClient(url,serviceKey,{auth:{persistSession:false,autoRefreshToken:false}});
 let accepted=0,failed=0,skipped=0,expired=0;
 const {data:batch,error:claimError}=await sb.rpc('claim_push_dispatch_batch',{p_limit:20});
 if(claimError) return json({success:false,error:claimError.message},500);
 for(const item of batch||[]){
  try{
   const [{data:n},{data:prefs},{data:devices}] = await Promise.all([
    sb.from('notifications').select('id,user_id,type,category,title,body,action_url,is_mandatory,metadata,created_at').eq('id',item.notification_id).maybeSingle(),
    sb.from('notification_preferences').select('*').eq('user_id',item.user_id).maybeSingle(),
    sb.from('push_subscriptions').select('id,endpoint,p256dh,auth,failure_count').eq('user_id',item.user_id).eq('is_active',true),
   ]);
   if(!n){await sb.rpc('complete_push_dispatch',{p_outbox_id:item.outbox_id,p_status:'skipped',p_error:'Notification no longer exists'});skipped++;continue;}
   const pref=prefs||{};
   const categoryAllowed = n.type==='push_test' ||
    ((n.type?.includes('subscription') || n.category==='subscription') ? pref.subscription_updates_enabled!==false :
     (n.type?.includes('service_request') || n.type?.includes('enquiry') || n.category==='business') ? pref.business_enquiries_enabled!==false :
     (n.type?.includes('order') || n.category==='orders') ? pref.orders_enabled!==false :
     n.type==='comment_reply' ? pref.replies_enabled!==false :
     n.type==='listing_comment' ? pref.comments_enabled!==false :
     n.category==='comments' ? (n.type==='comment_reply'?pref.replies_enabled!==false:pref.comments_enabled!==false) :
     n.category==='gifts' ? pref.gifts_enabled!==false :
     (n.type?.startsWith('referral') || n.type?.includes('marketer')) ? pref.referral_updates_enabled!==false :
     n.category==='marketing' ? pref.marketing_enabled===true :
     pref.system_alerts_enabled!==false);
   const allowed = n.is_mandatory===true || (pref.push_enabled!==false && categoryAllowed);
   if(!allowed){
    await sb.from('notification_delivery_logs').insert({user_id:item.user_id,notification_type:n.type,category:n.category,status:'skipped_by_preference',reason:'Push disabled by user preference',notification_id:n.id,attempt_count:item.attempts,metadata:{outbox_id:item.outbox_id}});
    await sb.rpc('complete_push_dispatch',{p_outbox_id:item.outbox_id,p_status:'skipped',p_error:'Disabled by notification preference'});skipped++;continue;
   }
   if(!devices?.length){
    await sb.from('notification_delivery_logs').insert({user_id:item.user_id,notification_type:n.type,category:n.category,status:'skipped',reason:'No active push subscriptions',notification_id:n.id,attempt_count:item.attempts,metadata:{outbox_id:item.outbox_id}});
    await sb.rpc('complete_push_dispatch',{p_outbox_id:item.outbox_id,p_status:'skipped',p_error:'No active push subscriptions'});skipped++;continue;
   }
   let successCount=0;
   for(const device of devices){
    try{
     const result=await sendWebPush(device.endpoint,{p256dh:device.p256dh,auth:device.auth},{
      title:n.title||'Zitro Market',body:safeNotificationBody(n),
      url:n.action_url||'/',notificationId:n.id,
      badge:NOTIFICATION_BADGE,
      image: typeof n.metadata?.image === 'string' ? n.metadata.image : undefined,
      tag: typeof n.metadata?.tag === 'string' ? n.metadata.tag : `zitro-${n.id}`,
      timestamp:new Date(n.created_at).getTime(),
     },process.env as Record<string,string|undefined>);
     if(result.ok){
      successCount++;accepted++;
      await sb.from('push_subscriptions').update({last_success_at:new Date().toISOString(),last_seen_at:new Date().toISOString(),failure_count:0}).eq('id',device.id);
      await sb.from('notification_delivery_logs').insert({user_id:item.user_id,notification_type:n.type,category:n.category,status:'provider_accepted',reason:'Push provider accepted request; device receipt and display are unconfirmed',notification_id:n.id,subscription_id:device.id,http_status:result.status,attempt_count:item.attempts,metadata:{outbox_id:item.outbox_id}});
     }else{
      if(result.status===404||result.status===410){expired++;await sb.from('push_subscriptions').update({is_active:false,last_failure_at:new Date().toISOString()}).eq('id',device.id);}
      else await sb.from('push_subscriptions').update({last_failure_at:new Date().toISOString(),failure_count:(device.failure_count||0)+1}).eq('id',device.id);
      failed++;
      await sb.from('notification_delivery_logs').insert({user_id:item.user_id,notification_type:n.type,category:n.category,status:result.status===404||result.status===410?'expired_subscription':'failed',reason:'Push service HTTP '+result.status,notification_id:n.id,subscription_id:device.id,http_status:result.status,attempt_count:item.attempts,metadata:{outbox_id:item.outbox_id}});
     }
    }catch(e){
     failed++;
     await sb.from('notification_delivery_logs').insert({user_id:item.user_id,notification_type:n.type,category:n.category,status:'failed',reason:String(e).slice(0,500),notification_id:n.id,subscription_id:device.id,attempt_count:item.attempts,metadata:{outbox_id:item.outbox_id}});
    }
   }
   await sb.rpc('complete_push_dispatch',{p_outbox_id:item.outbox_id,p_status:successCount?'sent':'failed',p_error:successCount?null:'No device accepted the push'});
  }catch(e){
   failed++;await sb.rpc('complete_push_dispatch',{p_outbox_id:item.outbox_id,p_status:'failed',p_error:String(e).slice(0,800)});
  }
 }

 // Process a bounded number of manually confirmed promotional campaign recipients.
 const {data:campaigns}=await sb.from('push_campaigns').select('id,title,body,destination_url,image_url').in('status',['queued','sending']).order('created_at',{ascending:true}).limit(1);
 let campaignsProcessed=0;
 for(const campaign of campaigns||[]){
  await sb.from('push_campaigns').update({status:'sending'}).eq('id',campaign.id);
  const {data:recipients,error:campaignClaimError}=await sb.rpc('claim_push_campaign_recipients',{p_campaign_id:campaign.id,p_limit:20});
  if(campaignClaimError) throw campaignClaimError;
  for(const recipient of recipients||[]){
   try{
    const since=new Date(Date.now()-24*60*60*1000).toISOString();
    const {count:recentPromo}=await sb.from('push_campaign_recipients').select('id',{count:'exact',head:true}).eq('user_id',recipient.user_id).eq('status','sent').gte('sent_at',since).neq('campaign_id',campaign.id);
    if((recentPromo||0)>0){
     await sb.rpc('complete_push_campaign_recipient',{p_recipient_id:recipient.recipient_id,p_status:'skipped',p_error:'Another promotional push was accepted within the previous 24 hours'});skipped++;continue;
    }
    const {data:pref}=await sb.from('notification_preferences').select('marketing_enabled,push_enabled').eq('user_id',recipient.user_id).maybeSingle();
    if(!pref?.marketing_enabled||pref.push_enabled===false){
     await sb.rpc('complete_push_campaign_recipient',{p_recipient_id:recipient.recipient_id,p_status:'skipped',p_error:'Marketing or push preference disabled'});skipped++;continue;
    }
    const {data:devices}=await sb.from('push_subscriptions').select('id,endpoint,p256dh,auth').eq('user_id',recipient.user_id).eq('is_active',true);
    if(!devices?.length){
     await sb.rpc('complete_push_campaign_recipient',{p_recipient_id:recipient.recipient_id,p_status:'skipped',p_error:'No active device subscription'});skipped++;continue;
    }
    let ok=false;
    for(const device of devices){
     try{
      const result=await sendWebPush(device.endpoint,{p256dh:device.p256dh,auth:device.auth},{title:campaign.title,body:campaign.body,url:campaign.destination_url,image:campaign.image_url||undefined,tag:'campaign-'+campaign.id,badge:NOTIFICATION_BADGE},process.env as Record<string,string|undefined>,'normal');
      if(result.ok){
       ok=true;accepted++;
       await sb.from('push_subscriptions').update({last_success_at:new Date().toISOString(),failure_count:0}).eq('id',device.id);
       await sb.from('notification_delivery_logs').insert({user_id:recipient.user_id,notification_type:'push_campaign',category:'marketing',status:'provider_accepted',reason:'Push provider accepted request; device receipt and display are unconfirmed',subscription_id:device.id,http_status:result.status,metadata:{campaign_id:campaign.id}});
      }else if(result.status===404||result.status===410){
       expired++;await sb.from('push_subscriptions').update({is_active:false,last_failure_at:new Date().toISOString()}).eq('id',device.id);
       await sb.from('notification_delivery_logs').insert({user_id:recipient.user_id,notification_type:'push_campaign',category:'marketing',status:'expired_subscription',reason:'Push service HTTP '+result.status,subscription_id:device.id,http_status:result.status,metadata:{campaign_id:campaign.id}});
      }else{
       failed++;
       await sb.from('push_subscriptions').update({last_failure_at:new Date().toISOString(),failure_count:(device.failure_count||0)+1}).eq('id',device.id);
       await sb.from('notification_delivery_logs').insert({user_id:recipient.user_id,notification_type:'push_campaign',category:'marketing',status:'failed',reason:'Push service HTTP '+result.status,subscription_id:device.id,http_status:result.status,metadata:{campaign_id:campaign.id}});
      }
     }catch(error){
      failed++;
      await sb.from('push_subscriptions').update({last_failure_at:new Date().toISOString(),failure_count:(device.failure_count||0)+1}).eq('id',device.id);
      await sb.from('notification_delivery_logs').insert({user_id:recipient.user_id,notification_type:'push_campaign',category:'marketing',status:'failed',reason:String(error).slice(0,500),subscription_id:device.id,metadata:{campaign_id:campaign.id}});
     }
    }
    await sb.rpc('complete_push_campaign_recipient',{p_recipient_id:recipient.recipient_id,p_status:ok?'sent':'failed',p_error:ok?null:'No device accepted the push'});
   }catch(error){
    failed++;
    await sb.rpc('complete_push_campaign_recipient',{p_recipient_id:recipient.recipient_id,p_status:'failed',p_error:String(error).slice(0,500)});
   }
  }
  const {count:pending}=await sb.from('push_campaign_recipients').select('id',{count:'exact',head:true}).eq('campaign_id',campaign.id).in('status',['queued','processing']);
  if(!pending) await sb.from('push_campaigns').update({status:'sent',completed_at:new Date().toISOString()}).eq('id',campaign.id);
  campaignsProcessed++;
 }
 return json({success:true,claimed:batch?.length||0,providerAccepted:accepted,providerRejected:failed,skipped,expired,campaignsProcessed,deliveryMeaning:'providerAccepted means only that the push service accepted the request; it does not confirm device receipt or notification display',timestamp:new Date().toISOString()});
}

export const Route=createFileRoute('/api/cron/push-dispatch')({
 server:{handlers:{GET:async({request})=>handlePushDispatch(request),POST:async({request})=>handlePushDispatch(request)}},
});
