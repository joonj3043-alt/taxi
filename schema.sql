-- Run once in a new Supabase project, then add the driver's auth UUID below.
create table public.taxi_admins (uid uuid primary key references auth.users(id));
create table public.taxi_settings (id int primary key check(id=1), accepting boolean not null default true, phone text not null default '');
insert into public.taxi_settings(id) values(1);
create table public.taxi_bookings (id uuid primary key default gen_random_uuid(), token uuid not null default gen_random_uuid(), pickup text not null, destination text not null, customer text not null, phone text not null, people int not null check(people between 1 and 4), starts timestamptz not null, duration int not null check(duration between 10 and 720 and duration%10=0), status text not null default '대기' check(status in ('대기','확정','거절','만료','취소')), deadline timestamptz not null default now()+interval '15 minutes', created timestamptz not null default now());
alter table public.taxi_admins enable row level security;
alter table public.taxi_settings enable row level security;
alter table public.taxi_bookings enable row level security;
revoke all on public.taxi_admins,public.taxi_settings,public.taxi_bookings from anon,authenticated;
create function public.taxi_is_admin() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.taxi_admins where uid=auth.uid()) $$;
create function public.taxi_available() returns jsonb language sql stable security definer set search_path='' as $$ select jsonb_build_object('accepting',s.accepting,'phone',s.phone,'busy',coalesce((select jsonb_agg(jsonb_build_object('starts',b.starts,'ends',b.starts+make_interval(mins=>b.duration+30))) from public.taxi_bookings b where b.status='확정' and b.starts+make_interval(mins=>b.duration+30)>now() and b.starts<now()+interval '31 days'),'[]'::jsonb)) from public.taxi_settings s where id=1 $$;
create function public.taxi_request(pickup text,destination text,customer text,phone text,people int,starts timestamptz,duration int) returns jsonb language plpgsql security definer set search_path='' as $$ declare r public.taxi_bookings; begin
perform pg_advisory_xact_lock(81721);
if not (select accepting from public.taxi_settings where id=1) then raise exception '온라인 예약 접수 중단'; end if;
if starts is null or starts<=now()+interval '15 minutes' or starts>now()+interval '30 days' or extract(minute from starts at time zone 'Asia/Seoul')::int%10<>0 or extract(second from starts)<>0 or duration is null or duration<10 or duration>720 or duration%10<>0 or people is null or people not between 1 and 4 or coalesce(length(trim(pickup)),0) not between 1 and 200 or coalesce(length(trim(destination)),0) not between 1 and 200 or coalesce(length(trim(customer)),0) not between 1 and 60 or coalesce(phone,'') !~ '^01[016789][0-9]{7,8}$' then raise exception '입력 내용을 확인하세요'; end if;
if exists(select 1 from public.taxi_bookings b where b.status='확정' and b.starts<taxi_request.starts+make_interval(mins=>taxi_request.duration+30) and b.starts+make_interval(mins=>b.duration+30)>taxi_request.starts) then raise exception '예약 마감: 전화 문의 바랍니다'; end if;
if (select count(*) from public.taxi_bookings b where b.phone=taxi_request.phone and b.created>now()-interval '15 minutes')>=3 then raise exception '요청 횟수 초과: 전화 문의 바랍니다'; end if;
insert into public.taxi_bookings(pickup,destination,customer,phone,people,starts,duration) values(trim(pickup),trim(destination),trim(customer),phone,people,starts,duration) returning * into r;
return jsonb_build_object('id',r.id,'token',r.token,'deadline',r.deadline); end $$;
create function public.taxi_result(p_id uuid,p_token uuid) returns jsonb language sql stable security definer set search_path='' as $$ select jsonb_build_object('id',b.id,'starts',b.starts,'status',case when b.status='대기' and (b.deadline<=now() or b.starts<=now()) then '만료' else b.status end,'deadline',b.deadline) from public.taxi_bookings b where b.id=p_id and b.token=p_token $$;
create function public.taxi_list() returns jsonb language plpgsql security definer set search_path='' as $$ begin if not public.taxi_is_admin() then raise exception '권한 없음'; end if; update public.taxi_bookings set status='만료' where status='대기' and (deadline<=now() or starts<=now()); return coalesce((select jsonb_agg(to_jsonb(b)-'token' order by b.starts) from public.taxi_bookings b where b.created>now()-interval '90 days'),'[]'::jsonb); end $$;
create function public.taxi_decide(p_id uuid,p_action text,p_duration int) returns text language plpgsql security definer set search_path='' as $$ declare r public.taxi_bookings; begin if not public.taxi_is_admin() then raise exception '권한 없음'; end if; perform pg_advisory_xact_lock(81721); select * into r from public.taxi_bookings where id=p_id for update; if not found then raise exception '예약 없음'; end if;
if p_action='취소' and r.status='확정' then update public.taxi_bookings set status='취소' where id=p_id; return '취소'; end if;
if r.status<>'대기' then return r.status; end if;
if r.deadline<=now() or r.starts<=now() then update public.taxi_bookings set status='만료' where id=p_id; return '만료'; end if;
if p_action='거절' then update public.taxi_bookings set status='거절' where id=p_id; return '거절'; end if;
if p_action<>'확정' or p_duration is null or p_duration not between 10 and 720 or p_duration%10<>0 then raise exception '운행 시간 확인'; end if;
if exists(select 1 from public.taxi_bookings b where b.status='확정' and b.starts<r.starts+make_interval(mins=>p_duration+30) and b.starts+make_interval(mins=>b.duration+30)>r.starts) then raise exception '중복 예약'; end if;
update public.taxi_bookings set status='확정',duration=p_duration where id=p_id;
update public.taxi_bookings b set status='거절' where b.status='대기' and b.starts<r.starts+make_interval(mins=>p_duration+30) and b.starts+make_interval(mins=>b.duration+30)>r.starts;
return '확정'; end $$;
create function public.taxi_config(p_open boolean,p_phone text) returns void language plpgsql security definer set search_path='' as $$ begin if not public.taxi_is_admin() then raise exception '권한 없음'; end if; if p_phone is null or p_phone !~ '^01[016789][0-9]{7,8}$' then raise exception '휴대폰 번호 확인'; end if; perform pg_advisory_xact_lock(81721); update public.taxi_settings set accepting=p_open,phone=p_phone where id=1; end $$;
revoke execute on function public.taxi_is_admin(),public.taxi_available(),public.taxi_request(text,text,text,text,int,timestamptz,int),public.taxi_result(uuid,uuid),public.taxi_list(),public.taxi_decide(uuid,text,int),public.taxi_config(boolean,text) from public,anon,authenticated;
grant execute on function public.taxi_available(),public.taxi_request(text,text,text,text,int,timestamptz,int),public.taxi_result(uuid,uuid) to anon,authenticated;
grant execute on function public.taxi_is_admin(),public.taxi_list(),public.taxi_decide(uuid,text,int),public.taxi_config(boolean,text) to authenticated;
-- After creating the driver in Authentication > Users, run separately:
-- insert into public.taxi_admins(uid) values ('DRIVER_AUTH_UUID');
-- update public.taxi_settings set phone='01012345678' where id=1;
