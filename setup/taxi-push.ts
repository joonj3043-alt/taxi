import { createClient } from 'npm:@supabase/supabase-js@2';
import webpush from 'npm:web-push@3.6.7';
const env=(k:string)=>Deno.env.get(k)||'';
const origin=env('TAXI_ORIGIN')||'https://joonj3043-alt.github.io';
const cors={'Access-Control-Allow-Origin':origin,'Access-Control-Allow-Headers':'authorization, apikey, content-type, x-client-info','Access-Control-Allow-Methods':'POST, OPTIONS','Vary':'Origin'};
const respond=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,'Content-Type':'application/json'}});
const db=()=>createClient(env('SUPABASE_URL'),env('SUPABASE_SERVICE_ROLE_KEY'),{auth:{persistSession:false,autoRefreshToken:false}});
function allowedEndpoint(endpoint:unknown):endpoint is string {if(typeof endpoint!=='string'||endpoint.length>2048)return false;try{const u=new URL(endpoint);return u.protocol==='https:'&&!u.port&&!u.username&&!u.password&&(u.hostname==='fcm.googleapis.com'||u.hostname==='updates.push.services.mozilla.com'||u.hostname==='web.push.apple.com'||u.hostname.endsWith('.push.apple.com')||u.hostname.endsWith('.notify.windows.com'));}catch{return false}}
function setup(){webpush.setVapidDetails(env('VAPID_SUBJECT'),env('VAPID_PUBLIC_KEY'),env('VAPID_PRIVATE_KEY'))}
async function send(s:any,payload:unknown,ttl=120){if(!allowedEndpoint(s.endpoint))throw Error('지원하지 않는 푸시 주소');return webpush.sendNotification(s,JSON.stringify(payload),{TTL:ttl,urgency:'high',timeout:8000})}
Deno.serve(async(req)=>{if(req.method==='OPTIONS')return new Response(null,{headers:cors});if(req.method!=='POST')return respond({error:'Method not allowed'},405);try{
 const b=await req.json();const sup=db();
 // Webhook bypasses the gateway JWT check but requires a separate random secret.
 if(b.type==='INSERT'&&b.table==='taxi_push_jobs'&&b.schema==='public'){
  if(!env('TAXI_WEBHOOK_SECRET')||req.headers.get('x-taxi-secret')!==env('TAXI_WEBHOOK_SECRET'))return respond({error:'Unauthorized'},401);
  setup();const id=b.record?.id;if(typeof id!=='string')return respond({error:'Invalid job'},400);
  const {data:job,error:claimError}=await sup.from('taxi_push_jobs').update({claimed_at:new Date().toISOString()}).eq('id',id).is('claimed_at',null).gt('deadline',new Date().toISOString()).select('id,booking_id,deadline').maybeSingle();if(claimError)throw claimError;if(!job)return respond({skipped:true});
  const {data:booking,error:bookingError}=await sup.from('taxi_bookings').select('status,deadline').eq('id',job.booking_id).single();if(bookingError)throw bookingError;
  if(booking.status!=='대기'||Date.parse(booking.deadline)<=Date.now()){await sup.from('taxi_push_jobs').update({result:'expired_or_processed'}).eq('id',id);return respond({skipped:true})}
  const {data:admins,error:ae}=await sup.from('taxi_admins').select('uid');if(ae)throw ae;const ids=(admins||[]).map(x=>x.uid);if(!ids.length)return respond({skipped:true});
  const {data:devices,error:de}=await sup.from('taxi_push_devices').select('endpoint,subscription').in('owner',ids);if(de)throw de;
  let sent=0,failed=0;await Promise.all((devices||[]).map(async d=>{try{const ttl=Math.max(0,Math.min(120,Math.floor((Date.parse(job.deadline)-Date.now())/1000)));if(!ttl)return;await send(d.subscription,{id:job.id},ttl);sent++}catch(e:any){failed++;if([404,410].includes(e?.statusCode))await sup.from('taxi_push_devices').delete().eq('endpoint',d.endpoint)}}));
  await sup.from('taxi_push_jobs').update({result:`sent:${sent};failed:${failed}`}).eq('id',id);return respond({sent,failed});
 }
 if(req.headers.get('origin')!==origin)return respond({error:'Origin not allowed'},403);
 const jwt=req.headers.get('authorization')?.replace(/^Bearer\s+/i,'')||'';if(!jwt)return respond({error:'로그인 필요'},401);
 const {data:{user},error:ue}=await sup.auth.getUser(jwt);if(ue||!user)return respond({error:'로그인 필요'},401);
 const {data:admin,error:ad}=await sup.from('taxi_admins').select('uid').eq('uid',user.id).maybeSingle();if(ad||!admin)return respond({error:'권한 없음'},403);
 if(b.action==='key'){if(!env('VAPID_PUBLIC_KEY'))return respond({error:'알림 서버 키 설정 필요'},503);return respond({publicKey:env('VAPID_PUBLIC_KEY')})}
 if(b.action==='subscribe'){const s=b.subscription;if(!s||!allowedEndpoint(s.endpoint)||!/^[A-Za-z0-9_-]{87}$/.test(s.keys?.p256dh||'')||!/^[A-Za-z0-9_-]{22}$/.test(s.keys?.auth||''))return respond({error:'지원하지 않는 구독 정보'},400);const {error}=await sup.from('taxi_push_devices').upsert({endpoint:s.endpoint,owner:user.id,subscription:{endpoint:s.endpoint,keys:{p256dh:s.keys.p256dh,auth:s.keys.auth}},updated_at:new Date().toISOString()});if(error)throw error;return respond({ok:true})}
 if(!allowedEndpoint(b.endpoint))return respond({error:'구독 주소 확인'},400);
 if(b.action==='unsubscribe'){const {error}=await sup.from('taxi_push_devices').delete().eq('owner',user.id).eq('endpoint',b.endpoint);if(error)throw error;return respond({ok:true})}
 if(b.action==='test'){const {data,error}=await sup.from('taxi_push_devices').select('subscription').eq('owner',user.id).eq('endpoint',b.endpoint).maybeSingle();if(error)throw error;if(!data)return respond({error:'알림 켜기를 다시 눌러 주세요'},404);setup();await send(data.subscription,{test:true},60);return respond({ok:true})}
 return respond({error:'Invalid action'},400);
 }catch{ return respond({error:'알림 처리 실패 · 서버 설정과 로그를 확인하세요'},500) }});
