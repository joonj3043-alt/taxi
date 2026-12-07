-- Run ONLY in the 우리통신마트 Supabase project, not the taxi project.
begin;
create table if not exists public.syon_affiliate_admins(uid uuid primary key references auth.users(id) on delete cascade);
create table if not exists public.syon_affiliate_partners(code text primary key, name text not null, enabled boolean not null default true);
insert into public.syon_affiliate_partners(code,name,enabled) values ('SYON-TAXI-001','춘천콜밴용달',false) on conflict(code) do nothing;
create table if not exists public.syon_affiliate_leads(
 id uuid primary key, partner_code text not null references public.syon_affiliate_partners(code),
 created_at timestamptz not null default now(), customer text not null, phone text not null,
 details jsonb not null, consent_at timestamptz not null default now(), consent_version text not null default 'v1',
 status text not null default 'received' check(status in ('received','consulting','scheduled','completed','cancelled')),
 reward integer not null default 0 check(reward between 0 and 10000000), paid boolean not null default false,
 updated_at timestamptz not null default now(), check(not paid or (status='completed' and reward>0)), check(status='completed' or reward=0)
);
alter table public.syon_affiliate_admins enable row level security;
alter table public.syon_affiliate_partners enable row level security;
alter table public.syon_affiliate_leads enable row level security;
revoke all on public.syon_affiliate_admins,public.syon_affiliate_partners,public.syon_affiliate_leads from public,anon,authenticated;
create or replace function public.syon_affiliate_submit(p_id uuid,p_code text,p_customer text,p_phone text,p_details jsonb,p_consent boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare existing public.syon_affiliate_leads; n integer;
begin
 if p_id is null or p_consent is distinct from true or p_customer is null or length(trim(p_customer)) not between 1 and 60 or p_phone is null or p_phone !~ '^010[0-9]{8}$' or p_details is null or jsonb_typeof(p_details)<>'object' or length(p_details::text)>2000 then raise exception '입력 정보를 확인해 주세요.'; end if;
 if not exists(select 1 from public.syon_affiliate_partners where code=p_code and enabled) then raise exception '현재 접수할 수 없습니다.'; end if;
 if coalesce(p_details->>'mobile','') not in ('LG U+','SKT','KT','알뜰폰','모름') or coalesce(p_details->>'internet','') not in ('LG U+','SK','KT','기타','없음','모름') or coalesce(p_details->>'preferred','') not in ('LG U+','SK','KT','상담 후 결정') or coalesce(p_details->>'product','') not in ('인터넷만','인터넷 + TV','상담 후 결정') or coalesce(p_details->>'contract','') not in ('약정 만료','약정 기간 남음','신규 설치','모름') or length(coalesce(p_details->>'memo',''))>500 or (p_details - array['mobile','internet','preferred','product','contract','memo']) <> '{}'::jsonb then raise exception '상품 정보를 확인해 주세요.'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('affiliate:'||p_code,0));
 select * into existing from public.syon_affiliate_leads where id=p_id;
 if found then
  if existing.partner_code=p_code and existing.customer=trim(p_customer) and existing.phone=p_phone and existing.details=p_details then return jsonb_build_object('accepted',true); end if;
  raise exception '새로 신청해 주세요.';
 end if;
 select count(*) into n from public.syon_affiliate_leads where partner_code=p_code and created_at>now()-interval '1 day';
 if n>=100 then raise exception '현재 접수가 많습니다. 나중에 다시 시도해 주세요.'; end if;
 select count(*) into n from public.syon_affiliate_leads where partner_code=p_code and phone=p_phone and created_at>now()-interval '15 minutes';
 if n>=3 then raise exception '최근 신청 내역이 있습니다. 잠시 후 다시 시도해 주세요.'; end if;
 insert into public.syon_affiliate_leads(id,partner_code,customer,phone,details) values(p_id,p_code,trim(p_customer),p_phone,p_details);
 return jsonb_build_object('accepted',true);
end $$;
create or replace function public.syon_affiliate_stats(p_code text) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('received',count(*),'completed',count(*) filter(where status='completed'),'pending_reward',coalesce(sum(reward) filter(where status='completed' and not paid),0),'paid_reward',coalesce(sum(reward) filter(where paid),0)) from public.syon_affiliate_leads where partner_code=p_code
$$;
create or replace function public.syon_affiliate_is_admin() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.syon_affiliate_admins where uid=auth.uid()) $$;
create or replace function public.syon_affiliate_admin_list() returns jsonb language plpgsql security definer set search_path='' as $$ begin
 if not public.syon_affiliate_is_admin() then raise exception '관리자 권한이 없습니다.'; end if;
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select l.*,p.name as partner_name from public.syon_affiliate_leads l join public.syon_affiliate_partners p on p.code=l.partner_code order by l.created_at desc limit 500) x),'[]'::jsonb);
end $$;
create or replace function public.syon_affiliate_admin_update(p_id uuid,p_status text,p_reward integer,p_paid boolean) returns void language plpgsql security definer set search_path='' as $$ begin
 if not public.syon_affiliate_is_admin() then raise exception '관리자 권한이 없습니다.'; end if;
 if p_status is null or p_status not in ('received','consulting','scheduled','completed','cancelled') or p_reward is null or p_reward not between 0 and 10000000 or p_paid is null or (p_status<>'completed' and (p_reward<>0 or p_paid)) or (p_paid and p_reward=0) then raise exception '상태와 수익을 확인해 주세요.'; end if;
 update public.syon_affiliate_leads set status=p_status,reward=p_reward,paid=p_paid,updated_at=now() where id=p_id;
 if not found then raise exception '접수 내역이 없습니다.'; end if;
end $$;
revoke all on function public.syon_affiliate_submit(uuid,text,text,text,jsonb,boolean),public.syon_affiliate_stats(text),public.syon_affiliate_is_admin(),public.syon_affiliate_admin_list(),public.syon_affiliate_admin_update(uuid,text,integer,boolean) from public,anon,authenticated;
grant execute on function public.syon_affiliate_submit(uuid,text,text,text,jsonb,boolean),public.syon_affiliate_stats(text) to service_role;
grant execute on function public.syon_affiliate_is_admin(),public.syon_affiliate_admin_list(),public.syon_affiliate_admin_update(uuid,text,integer,boolean) to authenticated;
commit;
-- After identifying the 우리통신마트 administrator Auth UID, execute separately:
-- insert into public.syon_affiliate_admins(uid) values ('관리자 UUID') on conflict do nothing;
