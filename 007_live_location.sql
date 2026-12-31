-- FANBUS r3, SOURCE ONLY. Run only in reviewed staging after006.
-- Latest location only, not route history. No anonymous/public location access.
begin;
create table public.fanbus_live_locations (
  trip_id uuid primary key references public.fanbus_trips(id) on delete cascade,
  sharing_id uuid not null,
  is_sharing boolean not null default false,
  latitude double precision,
  longitude double precision,
  accuracy_m double precision,
  captured_at timestamptz,
  received_at timestamptz,
  check ((latitude is null and longitude is null and accuracy_m is null and captured_at is null and received_at is null)
    or (latitude is not null and longitude is not null and accuracy_m is not null and captured_at is not null and received_at is not null
      and latitude between -90 and 90 and longitude between -180 and 180 and accuracy_m between 0 and 40075000))
);
alter table public.fanbus_live_locations enable row level security;
revoke all on public.fanbus_live_locations from public,anon,authenticated;
grant select on public.fanbus_live_locations to authenticated;
create policy fanbus_live_read on public.fanbus_live_locations for select to authenticated using (
  public.fanbus_is_verified_member() and (
    public.fanbus_is_admin()
    or exists(select 1 from public.fanbus_trips t where t.id=fanbus_live_locations.trip_id and t.driver_id=auth.uid())
    or exists(select 1 from public.fanbus_bookings b where b.trip_id=fanbus_live_locations.trip_id and b.fan_id=auth.uid())
  )
);

create function public.fanbus_start_location(p_trip_id uuid,p_sharing_id uuid,p_previous_sharing_id uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_previous public.fanbus_live_locations%rowtype;
begin
  if auth.uid() is null or not public.fanbus_is_verified_member() then raise exception 'LOGIN_REQUIRED' using errcode='42501'; end if;
  if p_sharing_id is null then raise exception 'INVALID_LOCATION'; end if;
  perform 1 from public.fanbus_trips t join public.fanbus_drivers d on d.user_id=t.driver_id
    where t.id=p_trip_id and t.driver_id=auth.uid() and d.status='approved' and t.status in ('open','full');
  if not found then raise exception 'DRIVER_TRIP_REQUIRED' using errcode='42501'; end if;
  select * into v_previous from public.fanbus_live_locations where trip_id=p_trip_id for update;
  if found then
    if v_previous.sharing_id=p_sharing_id then
      if not v_previous.is_sharing then raise exception 'LOCATION_SHARING_STOPPED'; end if;
      return p_sharing_id;
    end if;
    if v_previous.sharing_id is distinct from p_previous_sharing_id then raise exception 'LOCATION_STATE_CHANGED'; end if;
    update public.fanbus_live_locations set sharing_id=p_sharing_id,is_sharing=true,
      latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null where trip_id=p_trip_id;
  else
    if p_previous_sharing_id is not null then raise exception 'LOCATION_STATE_CHANGED'; end if;
    insert into public.fanbus_live_locations(trip_id,sharing_id,is_sharing) values(p_trip_id,p_sharing_id,true);
  end if;
  return p_sharing_id;
end;
$$;

create function public.fanbus_update_location(p_trip_id uuid,p_sharing_id uuid,p_lat double precision,
  p_lng double precision,p_accuracy double precision,p_captured_at timestamptz)
returns void language plpgsql security definer set search_path='' as $$
declare v_location public.fanbus_live_locations%rowtype;
begin
  if auth.uid() is null or not public.fanbus_is_verified_member() then raise exception 'LOGIN_REQUIRED' using errcode='42501'; end if;
  if p_sharing_id is null or p_lat is null or not(p_lat between -90 and 90)
    or p_lng is null or not(p_lng between -180 and 180)
    or p_accuracy is null or not(p_accuracy between 0 and 40075000)
    or p_captured_at is null or p_captured_at>clock_timestamp()+interval '2 minutes'
    or p_captured_at<clock_timestamp()-interval '2 minutes' then raise exception 'INVALID_LOCATION'; end if;
  perform 1 from public.fanbus_trips t join public.fanbus_drivers d on d.user_id=t.driver_id
    where t.id=p_trip_id and t.driver_id=auth.uid() and d.status='approved' and t.status in ('open','full');
  if not found then raise exception 'DRIVER_TRIP_REQUIRED' using errcode='42501'; end if;
  select * into v_location from public.fanbus_live_locations where trip_id=p_trip_id for update;
  if not found or not v_location.is_sharing or v_location.sharing_id<>p_sharing_id then raise exception 'LOCATION_SHARING_STOPPED'; end if;
  if v_location.captured_at is not null and v_location.captured_at>p_captured_at then return; end if;
  update public.fanbus_live_locations set latitude=p_lat,longitude=p_lng,accuracy_m=p_accuracy,
    captured_at=p_captured_at,received_at=clock_timestamp() where trip_id=p_trip_id;
end;
$$;

create function public.fanbus_stop_location(p_trip_id uuid,p_sharing_id uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or not public.fanbus_is_verified_member() then raise exception 'LOGIN_REQUIRED' using errcode='42501'; end if;
  if p_sharing_id is null then raise exception 'INVALID_LOCATION'; end if;
  if not public.fanbus_is_admin() and not exists(select 1 from public.fanbus_trips t where t.id=p_trip_id and t.driver_id=auth.uid())
    then raise exception 'DRIVER_TRIP_REQUIRED' using errcode='42501'; end if;
  -- The matching session is revoked under the same row lock as updates.
  -- A late GPS update cannot reactivate it. An old stop cannot stop a newer session.
  insert into public.fanbus_live_locations(trip_id,sharing_id,is_sharing) values(p_trip_id,p_sharing_id,false)
  on conflict(trip_id) do update set is_sharing=false,latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null
    where fanbus_live_locations.sharing_id=p_sharing_id;
end;
$$;

-- Supabase Realtime must publish this table for the passenger stream.
do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') and not exists(
    select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='fanbus_live_locations')
  then alter publication supabase_realtime add table public.fanbus_live_locations; end if;
end $$;
revoke all on function public.fanbus_start_location(uuid,uuid,uuid),public.fanbus_update_location(uuid,uuid,double precision,double precision,double precision,timestamptz),public.fanbus_stop_location(uuid,uuid) from public,anon,authenticated;
grant execute on function public.fanbus_start_location(uuid,uuid,uuid),public.fanbus_update_location(uuid,uuid,double precision,double precision,double precision,timestamptz),public.fanbus_stop_location(uuid,uuid) to authenticated;
commit;
