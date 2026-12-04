-- Existing v2 database only. Run once in Supabase SQL Editor.
begin;
alter table public.taxi_settings add column if not exists services jsonb not null default '{"general":true,"airport":true,"long":true,"hospital":false,"regular":true}'::jsonb;
alter table public.taxi_bookings add column if not exists service text not null default 'general' check(service in ('general','airport','long','hospital','regular'));
drop function if exists public.taxi_request(text,text,text,text,int,timestamptz,int,text);
create or replace function public.taxi_available() returns jsonb language sql stable security definer set search_path='' as $$ select jsonb_build_object('accepting',s.accepting,'phone',s.phone,'services',s.services,'busy',coalesce((select jsonb_agg(jsonb_build_object('starts',b.starts,'ends',(case when b.mode='now' and b.status='확정' then greatest(b.starts+make_interval(mins=>b.duration+30),now()+interval '1 minute') else b.starts+make_interval(mins=>b.duration+30) end))) from public.taxi_bookings b where b.status='확정' and (case when b.mode='now' and b.status='확정' then greatest(b.starts+make_interval(mins=>b.duration+30),now()+interval '1 minute') else b.starts+make_interval(mins=>b.duration+30) end)>now() and b.starts<now()+interval '31 days'),'[]'::jsonb)) from public.taxi_settings s where id=1 $$;
create function public.taxi_request(pickup text,destination text,customer text,phone text,people int,starts timestamptz,duration int,p_mode text,p_service text default 'general') returns jsonb language plpgsql security definer set search_path='' as $$ declare r public.taxi_bookings; begin
perform pg_advisory_xact_lock(81721);
if not (select accepting from public.taxi_settings where id=1) then raise exception '온라인 예약 접수 중단'; end if;
if p_service is null or p_service not in ('general','airport','long','hospital','regular') or not coalesce((select (services->>p_service)::boolean from public.taxi_settings where id=1),false) then raise exception '현재 해당 서비스의 접수가 중단되었습니다'; end if;
if p_mode is null or p_mode not in ('now','later') then raise exception '예약 방식 확인'; end if; if p_mode='now' then starts:=now(); end if;
if starts is null or (p_mode='later' and (starts<=now()+interval '15 minutes' or starts>now()+interval '30 days' or extract(minute from starts at time zone 'Asia/Seoul')::int%10<>0 or extract(second from starts)<>0)) or duration is null or duration<10 or duration>720 or duration%10<>0 or people is null or people not between 1 and 4 or coalesce(length(trim(pickup)),0) not between 1 and 200 or coalesce(length(trim(destination)),0) not between 1 and 200 or coalesce(length(trim(customer)),0) not between 1 and 60 or coalesce(phone,'') !~ '^01[016789][0-9]{7,8}$' then raise exception '입력 내용을 확인하세요'; end if;
if exists(select 1 from public.taxi_bookings b where b.status='확정' and b.starts<taxi_request.starts+make_interval(mins=>taxi_request.duration+30) and (case when b.mode='now' and b.status='확정' then greatest(b.starts+make_interval(mins=>b.duration+30),now()+interval '1 minute') else b.starts+make_interval(mins=>b.duration+30) end)>taxi_request.starts) then raise exception '예약 마감: 전화 문의 바랍니다'; end if;
if (select count(*) from public.taxi_bookings b where b.phone=taxi_request.phone and b.created>now()-interval '15 minutes')>=3 then raise exception '요청 횟수 초과: 전화 문의 바랍니다'; end if;
insert into public.taxi_bookings(pickup,destination,customer,phone,people,starts,duration,mode,service,deadline) values(trim(pickup),trim(destination),trim(customer),phone,people,starts,duration,p_mode,p_service,now()+case when p_mode='now' then interval '2 minutes' else interval '15 minutes' end) returning * into r;
return jsonb_build_object('id',r.id,'token',r.token,'deadline',r.deadline); end $$;
create or replace function public.taxi_result(p_id uuid,p_token uuid) returns jsonb language sql stable security definer set search_path='' as $$ select jsonb_build_object('id',b.id,'mode',b.mode,'service',b.service,'starts',b.starts,'status',case when b.status='대기' and (b.deadline<=now() or (b.mode='later' and b.starts<=now())) then '만료' else b.status end,'deadline',b.deadline) from public.taxi_bookings b where b.id=p_id and b.token=p_token $$;
create or replace function public.taxi_service_config(p_service text,p_enabled boolean) returns void language plpgsql security definer set search_path='' as $$ begin
if not public.taxi_is_admin() then raise exception '권한 없음'; end if;
if p_service is null or p_service not in ('general','airport','long','hospital','regular') or p_enabled is null then raise exception '서비스 설정 확인'; end if;
perform pg_advisory_xact_lock(81721);
update public.taxi_settings set services=jsonb_set(services,array[p_service],to_jsonb(p_enabled),true) where id=1;
end $$;
revoke execute on function public.taxi_service_config(text,boolean),public.taxi_request(text,text,text,text,int,timestamptz,int,text,text) from public,anon,authenticated;
grant execute on function public.taxi_service_config(text,boolean) to authenticated;
grant execute on function public.taxi_request(text,text,text,text,int,timestamptz,int,text,text) to anon,authenticated;
commit;
