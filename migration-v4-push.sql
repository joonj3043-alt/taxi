-- Apply after v3; adds notification infrastructure only.
begin;
create table if not exists public.taxi_push_devices (
 endpoint text primary key, owner uuid not null references auth.users(id) on delete cascade,
 subscription jsonb not null, updated_at timestamptz not null default now()
);
create table if not exists public.taxi_push_jobs (
 id uuid primary key default gen_random_uuid(), booking_id uuid not null unique references public.taxi_bookings(id) on delete cascade,
 deadline timestamptz not null, created_at timestamptz not null default now(), claimed_at timestamptz, result text
);
alter table public.taxi_push_devices enable row level security;
alter table public.taxi_push_jobs enable row level security;
revoke all on public.taxi_push_devices, public.taxi_push_jobs from public, anon, authenticated;
grant select,insert,update,delete on public.taxi_push_devices, public.taxi_push_jobs to service_role;
create or replace function public.taxi_enqueue_push() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.taxi_push_jobs(booking_id,deadline) values(new.id,new.deadline) on conflict(booking_id) do nothing;
 return new;
end $$;
revoke all on function public.taxi_enqueue_push() from public,anon,authenticated;
drop trigger if exists taxi_enqueue_push_trigger on public.taxi_bookings;
create trigger taxi_enqueue_push_trigger after insert on public.taxi_bookings for each row execute function public.taxi_enqueue_push();
commit;
