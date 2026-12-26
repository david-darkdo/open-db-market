type Env = Record<string, string | undefined>;
const enc = new TextEncoder();
function b64url(bytes: Uint8Array) { let s=''; for (const b of bytes) s+=String.fromCharCode(b); return btoa(s).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,''); }
function unb64(value: string) { const s=value.replace(/-/g,'+').replace(/_/g,'/'); const raw=atob(s+'='.repeat((4-s.length%4)%4)); return Uint8Array.from(raw,c=>c.charCodeAt(0)); }
function concat(...parts: Uint8Array[]) { const out=new Uint8Array(parts.reduce((n,p)=>n+p.length,0)); let o=0; for(const p of parts){out.set(p,o);o+=p.length;} return out; }
async function sha256(v: BufferSource) { return new Uint8Array(await crypto.subtle.digest('SHA-256',v)); }
async function hmac(key: Uint8Array, data: Uint8Array) {
 const k=await crypto.subtle.importKey('raw',key as BufferSource,{name:'HMAC',hash:'SHA-256'},false,['sign']);
 return new Uint8Array(await crypto.subtle.sign('HMAC',k,data as BufferSource));
}
async function hkdfExpand(prk: Uint8Array, info: Uint8Array, length: number) {
 let t=new Uint8Array(0), out=new Uint8Array(0), i=1;
 while(out.length<length){t=await hmac(prk,concat(t,info,new Uint8Array([i++])));out=concat(out,t);}
 return out.slice(0,length);
}
function derToRaw(sig: Uint8Array) {
 if(sig.length===64) return sig;
 if(sig[0]!==0x30) return sig;
 let i=2; if(sig[i++]!==0x02) return sig; const rl=sig[i++]; let r=sig.slice(i,i+rl); i+=rl;
 if(sig[i++]!==0x02) return sig; const sl=sig[i++]; let s=sig.slice(i,i+sl);
 const trim=(v:Uint8Array)=>{while(v.length>32&&v[0]===0)v=v.slice(1);const o=new Uint8Array(32);o.set(v.slice(Math.max(0,v.length-32)),Math.max(0,32-v.length));return o;};
 return concat(trim(r),trim(s));
}
async function vapidToken(endpoint: string, pub: Uint8Array, priv: Uint8Array) {
 const url=new URL(endpoint), x=b64url(pub.slice(1,33)), y=b64url(pub.slice(33,65));
 const key=await crypto.subtle.importKey('jwk',{kty:'EC',crv:'P-256',x,y,d:b64url(priv),ext:true},{name:'ECDSA',namedCurve:'P-256'},false,['sign']);
 const header=b64url(enc.encode(JSON.stringify({typ:'JWT',alg:'ES256'})));
 const payload=b64url(enc.encode(JSON.stringify({aud:url.origin,exp:Math.floor(Date.now()/1000)+43200,sub:'https://zitromarket.com'})));
 const input=enc.encode(header+'.'+payload);
 const signature=derToRaw(new Uint8Array(await crypto.subtle.sign({name:'ECDSA',hash:'SHA-256'},key,input)));
 return header+'.'+payload+'.'+b64url(signature);
}
async function encryptPayload(subscription: {p256dh:string;auth:string}, payload: Uint8Array) {
 const uaPub=unb64(subscription.p256dh), authSecret=unb64(subscription.auth);
 const receiver=await crypto.subtle.importKey('raw',uaPub,{name:'ECDH',namedCurve:'P-256'},false,[]);
 const ephemeral=await crypto.subtle.generateKey({name:'ECDH',namedCurve:'P-256'},true,['deriveBits']);
 const asPub=new Uint8Array(await crypto.subtle.exportKey('raw',ephemeral.publicKey));
 const shared=new Uint8Array(await crypto.subtle.deriveBits({name:'ECDH',public:receiver},ephemeral.privateKey,256));
 const authPrk=await hmac(authSecret,shared);
 const ikm=await hkdfExpand(authPrk,concat(enc.encode('WebPush: info\0'),uaPub,asPub),32);
 const salt=crypto.getRandomValues(new Uint8Array(16));
 const prk=await hmac(salt,ikm);
 const cek=await hkdfExpand(prk,enc.encode('Content-Encoding: aes128gcm\0'),16);
 const nonce=await hkdfExpand(prk,enc.encode('Content-Encoding: nonce\0'),12);
 const key=await crypto.subtle.importKey('raw',cek,{name:'AES-GCM'},false,['encrypt']);
 const record=concat(payload,new Uint8Array([2]));
 const cipher=new Uint8Array(await crypto.subtle.encrypt({name:'AES-GCM',iv:nonce,tagLength:128},key,record));
 const rs=new Uint8Array([0,0,16,0]);
 return concat(salt,rs,new Uint8Array([asPub.length]),asPub,cipher);
}
export async function sendWebPush(endpoint: string, keys: {p256dh:string;auth:string}, payload: unknown, env: Env, urgency: 'high' | 'normal' = 'high') {
 const pub=env.VAPID_PUBLIC_KEY||'', priv=env.VAPID_PRIVATE_KEY||'';
 if(!pub||!priv) throw new Error('VAPID_NOT_CONFIGURED');
 const publicBytes=unb64(pub), privateBytes=unb64(priv);
 if(publicBytes.length!==65||privateBytes.length!==32) throw new Error('INVALID_VAPID_KEYS');
 const token=await vapidToken(endpoint,publicBytes,privateBytes);
 const body=await encryptPayload(keys,enc.encode(JSON.stringify(payload)));
 const response=await fetch(endpoint,{method:'POST',headers:{
  Authorization:'vapid t='+token+', k='+pub,
  'Crypto-Key':'p256ecdsa='+pub,
  'Content-Encoding':'aes128gcm','Content-Type':'application/octet-stream',
  // Visible, time-sensitive marketplace events must wake Android devices promptly.
  // Promotional campaigns opt into normal priority to respect background delivery quotas.
  TTL:urgency==='high'?'3600':'86400',Urgency:urgency,
 },body,signal:AbortSignal.timeout(8000)});
 return {status:response.status,ok:response.status>=200&&response.status<300};
}
