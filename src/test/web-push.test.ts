import { afterEach, describe, expect, it, vi } from 'vitest';
import { webcrypto } from 'node:crypto';
import { sendWebPush } from '@/lib/web-push.server';

const b64url=(bytes:Uint8Array)=>{
 let binary='';for(const byte of bytes)binary+=String.fromCharCode(byte);
 return btoa(binary).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
};

async function makeKeys(){
 const vapid=await webcrypto.subtle.generateKey({name:'ECDSA',namedCurve:'P-256'},true,['sign','verify']);
 const vapidPublic=b64url(new Uint8Array(await webcrypto.subtle.exportKey('raw',vapid.publicKey)));
 const vapidPrivate=(await webcrypto.subtle.exportKey('jwk',vapid.privateKey)).d!;
 const receiver=await webcrypto.subtle.generateKey({name:'ECDH',namedCurve:'P-256'},true,['deriveBits']);
 const p256dh=b64url(new Uint8Array(await webcrypto.subtle.exportKey('raw',receiver.publicKey)));
 const auth=b64url(webcrypto.getRandomValues(new Uint8Array(16)));
 return {vapidPublic,vapidPrivate,subscription:{p256dh,auth}};
}

describe('Web Push delivery',()=>{
 afterEach(()=>vi.unstubAllGlobals());

 it('encrypts a payload and sends a VAPID-authenticated aes128gcm request',async()=>{
  vi.stubGlobal('crypto',webcrypto);
  const keys=await makeKeys();
  let requestInit:RequestInit|undefined;
  vi.stubGlobal('fetch',vi.fn(async(_input:RequestInfo|URL,init?:RequestInit)=>{
   requestInit=init;return {status:201,ok:true} as Response;
  }));
  const result=await sendWebPush('https://push.example.test/send/abc',keys.subscription,
   {title:'Zitro Market',body:'Test push',url:'/activity'},
   {VAPID_PUBLIC_KEY:keys.vapidPublic,VAPID_PRIVATE_KEY:keys.vapidPrivate});
  expect(result).toEqual({status:201,ok:true});
  expect(requestInit?.method).toBe('POST');
  const headers=new Headers(requestInit?.headers);
  expect(headers.get('Authorization')).toMatch(/^vapid t=/);
  expect(headers.get('Content-Encoding')).toBe('aes128gcm');
  expect(headers.get('TTL')).toBe('3600');
  expect(headers.get('Urgency')).toBe('high');
  expect(requestInit?.body).toBeInstanceOf(Uint8Array);
  expect((requestInit?.body as Uint8Array).length).toBeGreaterThan(80);
 });

 it('uses normal priority only when explicitly requested for non-urgent campaigns',async()=>{
  vi.stubGlobal('crypto',webcrypto);
  const keys=await makeKeys();
  let requestInit:RequestInit|undefined;
  vi.stubGlobal('fetch',vi.fn(async(_input:RequestInfo|URL,init?:RequestInit)=>{
   requestInit=init;return {status:201,ok:true} as Response;
  }));
  await sendWebPush('https://push.example.test/send/abc',keys.subscription,{title:'Campaign'},
   {VAPID_PUBLIC_KEY:keys.vapidPublic,VAPID_PRIVATE_KEY:keys.vapidPrivate},'normal');
  const headers=new Headers(requestInit?.headers);
  expect(headers.get('Urgency')).toBe('normal');
  expect(headers.get('TTL')).toBe('86400');
 });

 it('fails closed when VAPID credentials are absent',async()=>{
  await expect(sendWebPush('https://push.example.test/send/abc',{p256dh:'x',auth:'y'},{},{ }))
   .rejects.toThrow('VAPID_NOT_CONFIGURED');
 });
});
