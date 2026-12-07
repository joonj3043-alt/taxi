import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
const origin='https://joonj3043-alt.github.io';
const cors={'Access-Control-Allow-Origin':origin,'Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type','Access-Control-Allow-Methods':'POST, OPTIONS','Vary':'Origin'};
function reply(data:unknown,status=200){return new Response(JSON.stringify(data),{status,headers:{...cors,'Content-Type':'application/json','Cache-Control':'no-store'}})}
Deno.serve(async req=>{
 if(req.headers.get('origin')!==origin)return reply({error:'허용되지 않은 요청입니다.'},403);
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers:cors});
 if(req.method!=='POST')return reply({error:'POST only'},405);
 try{
 const raw=await req.text();if(raw.length>5000)return reply({error:'입력 내용이 너무 깁니다.'},400);
 const b=JSON.parse(raw);const url=Deno.env.get('AFFILIATE_CENTRAL_URL'),secret=Deno.env.get('AFFILIATE_CENTRAL_SERVICE_KEY');
 if(!url||!secret)return reply({error:'제휴 접수 서버 준비 중입니다.'},503);
 const central=createClient(url,secret,{auth:{persistSession:false,autoRefreshToken:false}});
 const code='SYON-TAXI-001'; // Server-controlled attribution, not provided by the browser.
 if(b.action==='submit'){
 if(typeof b.id!=='string'||!(/^[0-9a-f-]{36}$/i.test(b.id))||typeof b.customer!=='string'||typeof b.phone!=='string'||b.consent!==true||!b.details||typeof b.details!=='object'||Array.isArray(b.details))return reply({error:'입력 정보를 확인해 주세요.'},400);
 const {data,error}=await central.rpc('syon_affiliate_submit',{p_id:b.id,p_code:code,p_customer:b.customer,p_phone:b.phone,p_details:b.details,p_consent:true});
 if(error)return reply({error:'접수하지 못했습니다. 입력 내용 또는 최근 접수 여부를 확인하고 다시 시도해 주세요.'},400);
 return reply(data);
 }
 if(b.action==='stats'){
 const auth=req.headers.get('authorization')||'';if(!auth.startsWith('Bearer '))return reply({error:'로그인이 필요합니다.'},401);
 const taxi=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_ANON_KEY')!,{global:{headers:{Authorization:auth}},auth:{persistSession:false,autoRefreshToken:false}});
 const {data:user,error:ue}=await taxi.auth.getUser(auth.slice(7));if(ue||!user.user)return reply({error:'로그인이 필요합니다.'},401);
 const {data:allowed,error:ae}=await taxi.rpc('taxi_is_admin');if(ae||allowed!==true)return reply({error:'기사님 권한이 없습니다.'},403);
 const {data,error}=await central.rpc('syon_affiliate_stats',{p_code:code});if(error)return reply({error:'실적 조회에 실패했습니다.'},503);return reply(data);
 }
 return reply({error:'잘못된 요청입니다.'},400);
 }catch{return reply({error:'접수 서버 오류입니다. 잠시 후 다시 시도해 주세요.'},500)}
});
