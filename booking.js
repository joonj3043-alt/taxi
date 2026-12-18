/* Production candidate: extends the existing app without replacing its authentication or settings. */
(() => {
"use strict";
const by = id => document.getElementById(id);
const section=by('ccBooking'), form=by('ccForm'), desk=by('ccDesk'), msg=by('ccMessage'), times=by('ccTime');
const uuid=/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const durations=new Set([30,60,90,120,180,360]);
const chosenDuration=()=>Number(by("ccDuration").value);
const statuses=new Set(['대기','확정','거절','취소','만료','완료']);
let opened=false, slotsOK=false, modeOK=false, busy=false, sequence=0, sync=0, proof=null, listing=0;
const stamp=()=>new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Seoul'}).format(new Date());
const show=(node,text)=>node.textContent=text;
const select=(node,list)=>node.replaceChildren(...list.map(([value,label])=>new Option(label,value)));
const phone=()=>by('ccPhone').value.replace(/[-\s]/g,'');
const dateOK=x=>/^\d{4}-\d{2}-\d{2}$/.test(x);
const timeOK=x=>/^(?:[01]\d|2[0-3]):[0-5]0$/.test(x);
const coords=x=>x&&Number.isFinite(x.lat)&&Number.isFinite(x.lng)?x:{lat:null,lng:null};
const displayDate=x=>Number.isFinite(Date.parse(x))?new Intl.DateTimeFormat('ko-KR',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Seoul'}).format(new Date(x)):'';
function controls(){
 const later=by('ccMode').value==='later';
 by('ccWhen').hidden=!later;
 by('ccSubmit').disabled=!opened||busy||!modeOK||!durations.has(chosenDuration())||!by('ccService').value||(later&&(!slotsOK||!times.value));
 by('ccResultCheck').disabled=!proof||busy;
}
function options(){
 const service=by('ccService'), current=service.value;
 const keys=Object.keys(serviceInfo).filter(k=>state.services?.[k]===true);
 select(service, keys.length?keys.map(k=>[k,serviceInfo[k][0]]):[['','이용 가능한 서비스 없음']]);
 if(keys.includes(current)) service.value=current;
 const mode=by('ccMode'), old=mode.value;
 const available=[['now','즉시 예약'],['later','시간 예약']].filter(([k])=>state.services?.['mode_'+k]===true);
 select(mode,available.length?available:[['','이용 가능한 예약 방식 없음']]);
 if(available.some(([k])=>k===old)) mode.value=old;
 modeOK=state.accepting===true&&available.length>0;
 controls();
}
async function loadSlots(){
 const ticket=++sequence, day=by('ccDay').value, duration=chosenDuration(), earlier=times.value;
 slotsOK=false; times.disabled=true; select(times,[['','시간 확인 중']]); controls();
 if(!opened||by('ccMode').value!=='later')return;
 try{
  if(!dateOK(day)||!durations.has(duration))throw Error();
  const r=await rpc('ccvan_review_slots',{p_day:day,p_duration:duration});
  if(ticket!==sequence||day!==by('ccDay').value||duration!==chosenDuration()||!opened)return;
  if(!r||r.enabled!==true||r.duration!==duration||!Array.isArray(r.blocked_starts)||!r.blocked_starts.every(timeOK))throw Error();
  const closed=new Set(r.blocked_starts), set=[];
  for(let m=0;m<1440;m+=10){const t=String(Math.floor(m/60)).padStart(2,'0')+':'+String(m%60).padStart(2,'0');if(!closed.has(t))set.push([t,t]);}
  select(times,[['',set.length?'시간 선택':'선택 가능한 시간 없음'],...set]);
  if(set.some(([v])=>v===earlier))times.value=earlier;
  slotsOK=set.length>0;times.disabled=!slotsOK;
 }catch{
  if(ticket!==sequence)return;
  select(times,[['','시간 확인 불가']]);show(msg,'현재 예약 시간을 확인할 수 없습니다. 날짜를 다시 선택하거나 전화로 문의해 주세요.');
 }finally{if(ticket===sequence)controls();}
}
function safeError(e){
 const value=String(e?.message||'');
 if(/잠시 후 다시 신청|중복 예약|예약 마감|접수 중단|아직 열리지|시작 전 확정 예약만|시작한 확정 운행만/.test(value))return value;
 return '서버에서 요청을 완료하지 못했습니다. 결과를 확인하거나 전화로 문의해 주세요.';
}
async function refreshProof(){
 if(!proof)return;
 const local=proof;
 try{
  const r=await rpc('taxi_result',{p_id:local.id,p_token:local.token});
  if(local!==proof)return;
  if(!r||r.id!==local.id||!statuses.has(r.status))throw Error();
  show(by('ccResult'),'예약 상태: '+r.status+(r.starts?' · '+displayDate(r.starts):''));
 }catch{if(local===proof)show(by('ccResult'),'예약 상태를 확인하지 못했습니다. 다시 조회해 주세요.');}
}
by('ccResultCheck').onclick=refreshProof;
for(const id of ['ccDay','ccMode','ccDuration'])by(id).addEventListener('change',()=>{show(msg,'');void loadSlots();});
times.addEventListener('change',controls);
form.addEventListener('submit',async event=>{
 event.preventDefault();
 if(!opened||busy||!form.reportValidity()||by('ccSubmit').disabled)return;
 const m=by('ccMode').value, service=by('ccService').value, d=by('ccDay').value, t=times.value, tel=phone(), duration=chosenDuration();
 const from=by('from').value.trim(), to=by('to').value.trim(), customer=by('ccCustomer').value.trim();
 if(!durations.has(duration)||!from||!to||!customer||!/^01[016789]\d{7,8}$/.test(tel)||!(m==='now'||m==='later')||!by('ccConsent').checked||
   (m==='later'&&(!dateOK(d)||!timeOK(t)))){show(msg,'이름, 전화번호, 출발지·목적지, 예약 시간과 안내 확인을 다시 확인해 주세요.');return;}
 const a=coords(window.previewCoords), b=coords(window.destinationCoords);
 busy=true;controls();show(msg,'예약 접수 확인 중…');
 try{
  const r=await rpc('ccvan_review_request',{p_pickup:from,p_destination:to,p_customer:customer,p_phone:tel,p_people:Number(by('ccPeople').value),
    p_starts:m==='later'?d+'T'+t+':00+09:00':null,p_mode:m,p_service:service,
    p_pickup_detail:by('ccDetails').value.trim()||null,p_pickup_lat:a.lat,p_pickup_lng:a.lng,p_destination_lat:b.lat,p_destination_lng:b.lng,p_duration:duration});
  if(!uuid.test(r?.id||'')||!uuid.test(r?.token||'')||!Number.isFinite(Date.parse(r?.deadline)))throw Error();
  proof={id:r.id,token:r.token};by('ccReceipt').hidden=false;
  show(by('ccResult'),'예약 상태: 대기');show(msg,'예약 요청을 접수했습니다. 기사님이 수락하면 확정됩니다.');
  by('ccCustomer').value='';by('ccPhone').value='';by('ccConsent').checked=false;
 }catch(e){show(msg,safeError(e));if(m==='later')void loadSlots();}
 finally{busy=false;controls();}
});
async function renderDesk(){
 const generation=++listing;
 if(!opened||!driver||!admin){desk.hidden=true;by('ccList').replaceChildren();return;}
 desk.hidden=false;
 try{
  const rows=await rpc('taxi_list');
  if(generation!==listing||!opened||!driver||!admin)return;
  if(!Array.isArray(rows))throw Error();
  const items=[];
  for(const r of rows){
   if(!uuid.test(r?.id||'')||!statuses.has(r.status))continue;
   const article=document.createElement('article');article.className='cc-record';
   show(article.appendChild(document.createElement('b')),[r.status,serviceInfo[r.service]?.[0],displayDate(r.starts),Number.isFinite(r.duration)?r.duration+'분':''].filter(Boolean).join(' · '));
   show(article.appendChild(document.createElement('p')),[r.pickup,r.pickup_detail,r.destination,r.customer,r.phone].filter(x=>typeof x==='string'&&x).join(' / '));
   const starts=Date.parse(r.starts);
   const actions=r.status==='대기'?['확정','거절']:r.status==='확정'&&Number.isFinite(starts)?(starts>Date.now()?['취소']:['완료']):[];
   for(const action of actions){
    const button=document.createElement('button');button.type='button';show(button,action==='완료'?'운행 완료':'예약 '+action);
    button.addEventListener('click',async()=>{
     if(!opened||!driver||!admin||button.disabled||!window.confirm('이 예약을 '+action+'할까요?'))return;
     article.querySelectorAll('button').forEach(x=>x.disabled=true);
     try{
      const confirmed=await rpc('ccvan_review_decide',{p_id:r.id,p_action:action});
      if(!statuses.has(confirmed))throw Error();
      show(by('ccDeskMsg'),confirmed===action?'예약 '+confirmed+' 처리 완료.':'요청과 다른 현재 상태: '+confirmed);
     }catch(e){show(by('ccDeskMsg'),safeError(e));}
     finally{await renderDesk();}
    });
    article.append(button);
   }
   items.push(article);
  }
  by('ccList').replaceChildren(...items);if(!items.length)show(by('ccList'),'예약 내역이 없습니다.');
 }catch{if(generation===listing)show(by('ccList'),'예약 목록을 불러오지 못했습니다.');}
}
by('ccRefresh').onclick=renderDesk;
window.ccvanBookingRefresh=async()=>{
 const gen=++sync, wasOpen=opened;
 try{const open=await rpc('ccvan_review_status'); if(gen!==sync)return;opened=open===true;}
 catch{if(gen!==sync)return;opened=false;}
 section.hidden=!opened;
 by("ccBookingNav").hidden=!opened;
 if(!opened){++sequence;slotsOK=false;controls();desk.hidden=true;by('ccList').replaceChildren();return;}
 options();
 if(!wasOpen&&window.TAXI_BOOKING_MAP_KEY&&!document.querySelector('script[data-ccvan-map]')){
  for(const selector of ['#gps','#searchfrom','#searchplace'])document.querySelector(selector).hidden=false;
  const js=document.createElement('script');js.src='booking-location.js?v=merge1';js.dataset.ccvanMap='1';document.head.append(js);
 }
 if(!driver){await loadSlots();void refreshProof();}
 await renderDesk();
};
by('ccDay').min=stamp();by('ccDay').value=stamp();
})();
