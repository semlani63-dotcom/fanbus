-- FANBUS r3 source only, NOT EXECUTED. Fresh reviewed staging after001 and004.
-- Driver sets the fare; only the sole administrator can publish each trip.
begin;

create function public.fanbus_submit_trip(
  p_request_key text, p_origin text, p_destination text, p_bus_type text,
  p_departure_at timestamptz, p_seat_capacity integer, p_fare numeric,
  p_origin_lat double precision, p_origin_lng double precision,
  p_destination_lat double precision, p_destination_lng double precision
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_trip public.fanbus_trips%rowtype;
  v_driver public.fanbus_drivers%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED' using errcode='42501'; end if;
  if not public.fanbus_is_verified_member() then raise exception 'PHONE_VERIFICATION_REQUIRED' using errcode='42501'; end if;
  if p_request_key is null or length(p_request_key) not between 1 and 128
    or p_origin is null or length(trim(p_origin)) not between 1 and 200
    or p_destination is null or length(trim(p_destination)) not between 1 and 200
    or p_bus_type is null or length(trim(p_bus_type)) not between 1 and 100
    or p_departure_at is null or p_seat_capacity is null or p_seat_capacity<=0
    or p_fare is null or p_fare<=0 or p_fare>=10000000000 or p_fare<>round(p_fare,2)
    or p_origin_lat is null or not(p_origin_lat between -90 and 90)
    or p_origin_lng is null or not(p_origin_lng between -180 and 180)
    or p_destination_lat is null or not(p_destination_lat between -90 and 90)
    or p_destination_lng is null or not(p_destination_lng between -180 and 180)
  then raise exception 'INVALID_TRIP_REQUEST'; end if;

  -- Serialize this driver's submissions and retries. The fare is never taken
  -- from the administrator subscription price or a fixed invented amount.
  select * into v_driver from public.fanbus_drivers where user_id=auth.uid() for update;
  if not found then raise exception 'DRIVER_NOT_FOUND'; end if;
  select * into v_trip from public.fanbus_trips
    where driver_id=auth.uid() and client_request_key=p_request_key;
  if found then
    if v_trip.origin is distinct from trim(p_origin)
      or v_trip.destination is distinct from trim(p_destination)
      or v_trip.bus_type is distinct from trim(p_bus_type)
      or v_trip.departure_at is distinct from p_departure_at
      or v_trip.seat_capacity is distinct from p_seat_capacity
      or v_trip.fare is distinct from p_fare
      or v_trip.origin_lat is distinct from p_origin_lat or v_trip.origin_lng is distinct from p_origin_lng
      or v_trip.destination_lat is distinct from p_destination_lat or v_trip.destination_lng is distinct from p_destination_lng
    then raise exception 'TRIP_REQUEST_CONFLICT'; end if;
    return to_jsonb(v_trip);
  end if;
  if v_driver.status<>'approved' then raise exception 'DRIVER_NOT_APPROVED'; end if;
  if not exists(select 1 from public.fanbus_driver_subscriptions s
    where s.driver_id=auth.uid() and s.starts_at<=clock_timestamp() and s.ends_at>clock_timestamp())
  then raise exception 'ACTIVE_SUBSCRIPTION_REQUIRED'; end if;
  if p_departure_at<=clock_timestamp() then raise exception 'DEPARTURE_MUST_BE_FUTURE'; end if;
  insert into public.fanbus_trips(driver_id,origin,destination,bus_type,bus_year,
    departure_at,seat_capacity,fare,status,client_request_key,
    origin_lat,origin_lng,destination_lat,destination_lng)
  values(auth.uid(),trim(p_origin),trim(p_destination),trim(p_bus_type),v_driver.bus_year,
    p_departure_at,p_seat_capacity,p_fare,'pending',p_request_key,
    p_origin_lat,p_origin_lng,p_destination_lat,p_destination_lng)
  returning * into v_trip;
  insert into public.fanbus_admin_audit(actor_id,action,target_id,details)
    values(auth.uid(),'trip_submitted',v_trip.id,jsonb_build_object('driver_id',auth.uid()));
  return to_jsonb(v_trip);
end;
$$;

create function public.fanbus_review_trip(p_trip_id uuid,p_decision text,p_note text default '')
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_trip public.fanbus_trips%rowtype; v_driver_status text;
begin
  perform public.fanbus_require_admin();
  if p_trip_id is null or p_decision is null or p_decision not in ('approved','rejected')
    or p_note is null or length(p_note)>1000 then raise exception 'INVALID_TRIP_REVIEW'; end if;
  select * into v_trip from public.fanbus_trips where id=p_trip_id for update;
  if not found then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.status<>'pending' then
    -- A repeated successful approval still returns the original result after
    -- reservations have changed the status from open to full.
    if v_trip.review_decision=p_decision and v_trip.review_note=trim(p_note)
      and v_trip.reviewed_by=auth.uid() then return to_jsonb(v_trip); end if;
    raise exception 'TRIP_ALREADY_REVIEWED';
  end if;
  if p_decision='approved' then
    select status into v_driver_status from public.fanbus_drivers
      where user_id=v_trip.driver_id for update;
    if v_driver_status is distinct from 'approved' then raise exception 'DRIVER_NOT_APPROVED'; end if;
    if not exists(select 1 from public.fanbus_driver_subscriptions s where s.driver_id=v_trip.driver_id
      and s.starts_at<=clock_timestamp() and s.ends_at>clock_timestamp())
    then raise exception 'ACTIVE_SUBSCRIPTION_REQUIRED'; end if;
    if v_trip.departure_at<=clock_timestamp() then raise exception 'DEPARTURE_MUST_BE_FUTURE'; end if;
  end if;
  update public.fanbus_trips set status=case when p_decision='approved' then 'open' else 'rejected' end,
    review_decision=p_decision,review_note=trim(p_note),reviewed_by=auth.uid(),reviewed_at=clock_timestamp()
    where id=p_trip_id returning * into v_trip;
  insert into public.fanbus_admin_audit(actor_id,action,target_id,details)
    values(auth.uid(),'trip_review',p_trip_id,jsonb_build_object('decision',p_decision,'note',trim(p_note)));
  return to_jsonb(v_trip);
end;
$$;

create function public.fanbus_admin_trips(p_page integer default 0,p_status text default 'pending')
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_rows jsonb; v_count bigint;
begin
  perform public.fanbus_require_admin();
  if p_page is null or p_page<0 or p_page>1000000 or p_status is null
    or p_status not in ('all','pending','open','full','closed','rejected','draft')
  then raise exception 'INVALID_FILTER'; end if;
  select count(*) into v_count from public.fanbus_trips t where p_status='all' or t.status=p_status;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) into v_rows from (
    select t.*,d.first_name,d.last_name,d.phone as driver_phone,
      exists(select 1 from public.fanbus_driver_subscriptions s where s.driver_id=t.driver_id
        and s.starts_at<=now() and s.ends_at>now()) as subscription_active
    from public.fanbus_trips t join public.fanbus_drivers d on d.user_id=t.driver_id
    where p_status='all' or t.status=p_status
    order by t.created_at desc,t.id limit 50 offset(p_page::bigint*50)
  ) x;
  return jsonb_build_object('rows',v_rows,'total',v_count,'page',p_page,'pageSize',50);
end;
$$;

revoke all on function public.fanbus_submit_trip(text,text,text,text,timestamptz,integer,numeric,double precision,double precision,double precision,double precision) from public,anon,authenticated;
revoke all on function public.fanbus_review_trip(uuid,text,text) from public,anon,authenticated;
revoke all on function public.fanbus_admin_trips(integer,text) from public,anon,authenticated;
grant execute on function public.fanbus_submit_trip(text,text,text,text,timestamptz,integer,numeric,double precision,double precision,double precision,double precision),
  public.fanbus_review_trip(uuid,text,text),public.fanbus_admin_trips(integer,text) to authenticated;
commit;
