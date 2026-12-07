-- v6: after v5. Existing reservations/accounts are preserved. Run before uploading new frontend.
begin;
alter table public.taxi_bookings drop constraint if exists taxi_bookings_service_check;
alter table public.taxi_bookings add constraint taxi_bookings_service_check check(service in ('airport','long','cargo','moving','express','parcel','logistics','event','luggage','general','hospital','regular'));
alter table public.taxi_bookings drop constraint if exists taxi_bookings_people_check;
alter table public.taxi_bookings add constraint taxi_bookings_people_check check(people between 0 and 5);
alter table public.taxi_settings alter column services set default '{"airport": true, "long": true, "cargo": true, "moving": true, "express": true, "parcel": true, "logistics": true, "event": true, "luggage": true, "mode_now": true, "mode_later": true, "general": false, "hospital": false, "regular": false}'::jsonb;
update public.taxi_settings set services='{"airport": true, "long": true, "cargo": true, "moving": true, "express": true, "parcel": true, "logistics": true, "event": true, "luggage": true, "mode_now": true, "mode_later": true, "general": false, "hospital": false, "regular": false}'::jsonb || services || '{"general": false, "hospital": false, "regular": false}'::jsonb where id=1;
create or replace function public.taxi_request(pickup text,destination text,customer text,phone text,people int,starts timestamptz,duration int,p_mode text,p_service text default 'airport') returns jsonb language plpgsql security definer set search_path='' as $$ declare r public.taxi_bookings; begin
perform pg_advisory_xact_lock(81721);
if not (select accepting from public.taxi_settings where id=1) then raise exception '온라인 예약 접수 중단'; end if;
if p_service is null or p_service not in ('airport','long','cargo','moving','express','parcel','logistics','event','luggage') or not coalesce((select (services->>p_service)::boolean from public.taxi_settings where id=1),false) then raise exception '현재 해당 서비스의 접수가 중단되었습니다'; end if;
if p_mode is null or p_mode not in ('now','later') then raise exception '예약 방식 확인'; end if; if not coalesce((select (services->>('mode_'||p_mode))::boolean from public.taxi_settings where id=1),false) then raise exception '현재 해당 예약 방식의 접수가 중단되었습니다'; end if; if p_mode='now' then starts:=now(); end if;
if starts is null or (p_mode='later' and (starts<=now()+interval '15 minutes' or starts>now()+interval '30 days' or extract(minute from starts at time zone 'Asia/Seoul')::int%10<>0 or extract(second from starts)<>0)) or duration is null or duration<10 or duration>720 or duration%10<>0 or people is null or people not between 0 and 5 or (people=0 and p_service not in ('cargo','moving','express','parcel','logistics','event')) or coalesce(length(trim(pickup)),0) not between 1 and 200 or coalesce(length(trim(destination)),0) not between 1 and 200 or coalesce(length(trim(customer)),0) not between 1 and 60 or coalesce(phone,'') !~ '^01[016789][0-9]{7,8}$' then raise exception '입력 내용을 확인하세요'; end if;
if exists(select 1 from public.taxi_bookings b where b.status='확정' and b.starts<taxi_request.starts+make_interval(mins=>taxi_request.duration+30) and (case when b.mode='now' and b.status='확정' then greatest(b.starts+make_interval(mins=>b.duration+30),now()+interval '1 minute') else b.starts+make_interval(mins=>b.duration+30) end)>taxi_request.starts) then raise exception '예약 마감: 전화 문의 바랍니다'; end if;
if (select count(*) from public.taxi_bookings b where b.phone=taxi_request.phone and b.created>now()-interval '15 minutes')>=3 then raise exception '요청 횟수 초과: 전화 문의 바랍니다'; end if;
insert into public.taxi_bookings(pickup,destination,customer,phone,people,starts,duration,mode,service,deadline,member_uid) values(trim(pickup),trim(destination),trim(customer),phone,people,starts,duration,p_mode,p_service,now()+case when p_mode='now' then interval '2 minutes' else interval '15 minutes' end,auth.uid()) returning * into r;
return jsonb_build_object('id',r.id,'token',r.token,'deadline',r.deadline); end $$;
create or replace function public.taxi_service_config(p_service text,p_enabled boolean) returns void language plpgsql security definer set search_path='' as $$ begin
if not public.taxi_is_admin() then raise exception '권한 없음'; end if;
if p_service is null or p_service not in ('airport','long','cargo','moving','express','parcel','logistics','event','luggage','mode_now','mode_later') or p_enabled is null then raise exception '서비스 설정 확인'; end if;
perform pg_advisory_xact_lock(81721);
update public.taxi_settings set services=jsonb_set(services,array[p_service],to_jsonb(p_enabled),true) where id=1;
end $$;
revoke execute on function public.taxi_service_config(text,boolean),public.taxi_request(text,text,text,text,int,timestamptz,int,text,text) from public,anon,authenticated;
grant execute on function public.taxi_service_config(text,boolean) to authenticated;
grant execute on function public.taxi_request(text,text,text,text,int,timestamptz,int,text,text) to anon,authenticated;
commit;
