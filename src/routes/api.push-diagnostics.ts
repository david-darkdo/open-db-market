import { createFileRoute } from '@tanstack/react-router';

const allowed = new Set(['push_received','notification_show_attempted','notification_show_succeeded','notification_show_failed','notification_clicked']);
const buckets = new Map<string,{start:number,count:number}>();
const json = (data: unknown, status=200) => new Response(JSON.stringify(data), {status,headers:{'content-type':'application/json; charset=utf-8','cache-control':'no-store'}});
async function handle(request: Request) {
 if (request.method !== 'POST') return json({ok:false},405);
 const origin = request.headers.get('origin');
 if (origin && origin !== new URL(request.url).origin) return json({ok:false},403);
 const length = Number(request.headers.get('content-length') || 0);
 if (length > 2048) return json({ok:false},413);
 const ip = (request.headers.get('cf-connecting-ip') || 'unknown').slice(0,80);
 const now = Date.now(), bucket = buckets.get(ip);
 if (bucket && now-bucket.start < 60000 && bucket.count >= 30) return json({ok:false},429);
 if (!bucket || now-bucket.start >= 60000) buckets.set(ip,{start:now,count:1}); else bucket.count++;
 let body:any;
 try { body=await request.json(); } catch { return json({ok:false},400); }
 if (!body || typeof body !== 'object' || !allowed.has(body.event)) return json({ok:false},400);
 const id = typeof body.notificationId === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(body.notificationId) ? body.notificationId : null;
 const detail = body.event === 'notification_show_failed' && typeof body.detail === 'string' ? body.detail.replace(/[^A-Za-z0-9_.-]/g,'').slice(0,80) : null;
 const url=process.env['SUPABASE_URL']||process.env['VITE_SUPABASE_URL'], key=process.env['SUPABASE_SERVICE_ROLE_KEY'];
 if (!url || !key) return json({ok:false},503);
 const ipHash = await crypto.subtle.digest('SHA-256',new TextEncoder().encode(ip));
 const hash = Array.from(new Uint8Array(ipHash)).map(x=>x.toString(16).padStart(2,'0')).join('');
 const {createClient}=await import('@supabase/supabase-js');
 const sb=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
 const {error}=await sb.from('push_client_diagnostics').insert({event:body.event,notification_id:id,detail,ip_hash:hash});
 if (error) return json({ok:false},500);
 return json({ok:true},202);
}
export const Route=createFileRoute('/api/push-diagnostics')({server:{handlers:{POST:async({request})=>handle(request)}}});
