-- 기존 예약과 데이터 보존, 신규 온라인 예약만 중지
begin;
select pg_advisory_xact_lock(81721);
update public.taxi_settings set accepting=false where id=1;
commit;
