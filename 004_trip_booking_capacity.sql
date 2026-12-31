-- FANBUS r2: reservation capacity draft. NOT EXECUTED here.
-- Apply only after 001_admin.sql in a reviewed staging database.
-- Publication is granted only through the administrator review in migration006.
-- The owner explicitly approved per-trip review in the follow-up decisions.
-- No payment status is set to paid, and full capacity does NOT confirm departure.
begin;

create table public.fanbus_trips (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid not null references public.fanbus_drivers(user_id),
  origin text not null check (length(trim(origin)) between 1 and 200),
  destination text not null check (length(trim(destination)) between 1 and 200),
  bus_type text not null check (length(trim(bus_type)) between 1 and 100),
  bus_year integer not null check (bus_year >= 2010),
  departure_at timestamptz not null,
  seat_capacity integer not null check (seat_capacity > 0),
  booked_passengers integer not null default 0,
  fare numeric(12,2) not null check (fare > 0 and fare < 10000000000),
  currency text not null default 'DZD' check (currency = 'DZD'),
  status text not null default 'draft' check (status in ('draft','pending','rejected','open','full','closed')),
  origin_lat double precision,
  origin_lng double precision,
  destination_lat double precision,
  destination_lng double precision,
  client_request_key text not null default gen_random_uuid()::text check (length(client_request_key) between 1 and 128),
  review_decision text check (review_decision in ('approved','rejected')),
  review_note text not null default '' check (length(review_note)<=1000),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  unique(driver_id,client_request_key),
  check ((origin_lat is null and origin_lng is null) or (origin_lat is not null and origin_lng is not null and origin_lat between -90 and 90 and origin_lng between -180 and 180)),
  check ((destination_lat is null and destination_lng is null) or (destination_lat is not null and destination_lng is not null and destination_lat between -90 and 90 and destination_lng between -180 and 180)),
  created_at timestamptz not null default now(),
  check (booked_passengers >= 0 and booked_passengers <= seat_capacity),
  check (status not in ('open','full') or ((status='full') = (booked_passengers=seat_capacity)))
);
create index on public.fanbus_trips(departure_at,id) where status in ('open','full');

create table public.fanbus_bookings (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.fanbus_trips(id),
  fan_id uuid not null references auth.users(id) on delete restrict,
  request_key text not null check (length(request_key) between 1 and 128),
  passengers integer not null check (passengers > 0),
  fare numeric(12,2) not null check (fare > 0 and fare < 10000000000),
  total numeric generated always as (passengers::numeric * fare) stored,
  currency text not null check (currency = 'DZD'),
  -- Reservation snapshots keep a passenger's historical details readable even
  -- when a trip is later closed or no longer visible to other passengers.
  origin text not null,
  destination text not null,
  bus_type text not null,
  departure_at timestamptz not null,
  created_at timestamptz not null default now(),
  unique (fan_id,request_key)
);
create index on public.fanbus_bookings(fan_id,created_at desc,id);

alter table public.fanbus_trips enable row level security;
alter table public.fanbus_bookings enable row level security;
revoke all on public.fanbus_trips,public.fanbus_bookings from public,anon,authenticated;
grant select on public.fanbus_trips,public.fanbus_bookings to authenticated;
create policy fanbus_trip_read on public.fanbus_trips for select to authenticated
  using (public.fanbus_is_verified_member() and (
    (status in ('open','full') and departure_at > now())
    or driver_id=auth.uid()
    or public.fanbus_is_admin()
    or exists(select 1 from public.fanbus_bookings b where b.trip_id=fanbus_trips.id and b.fan_id=auth.uid())
  ));
create policy fanbus_booking_read on public.fanbus_bookings for select to authenticated
  using (fan_id=auth.uid() or public.fanbus_is_admin());

create function public.fanbus_reserve(
  p_trip_id uuid,
  p_request_key text,
  p_expected_fare numeric,
  p_passengers integer default 1
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_trip public.fanbus_trips%rowtype;
  v_booking public.fanbus_bookings%rowtype;
  v_fan uuid := auth.uid();
begin
  if v_fan is null then
    raise exception 'LOGIN_REQUIRED' using errcode='42501';
  end if;
  if not public.fanbus_is_verified_member() then
    raise exception 'PHONE_VERIFICATION_REQUIRED' using errcode='42501';
  end if;
  if p_trip_id is null or p_request_key is null
    or length(p_request_key) not between 1 and 128
    or p_passengers is null or p_passengers <= 0
    or p_expected_fare is null
    or p_expected_fare <= 0 or p_expected_fare >= 10000000000
    or p_expected_fare <> round(p_expected_fare,2)
  then raise exception 'INVALID_BOOKING_REQUEST'; end if;

  -- A successful retry must still return its original reservation after the
  -- bus became full or departed. Its stored price cannot be changed on retry.
  select * into v_booking from public.fanbus_bookings
    where fan_id=v_fan and request_key=p_request_key;
  if found then
    if v_booking.trip_id <> p_trip_id or v_booking.passengers <> p_passengers
      or v_booking.fare is distinct from p_expected_fare
    then raise exception 'BOOKING_REQUEST_CONFLICT'; end if;
    return to_jsonb(v_booking);
  end if;

  -- ALL reservations for this trip serialize on the same row. UI counters
  -- and a separate SELECT count(*) cannot protect the final seat on their own.
  select * into v_trip from public.fanbus_trips
    where id=p_trip_id for update;
  if not found then raise exception 'TRIP_NOT_FOUND'; end if;

  -- Two same-key/same-trip calls can have reached the lock together.
  select * into v_booking from public.fanbus_bookings
    where fan_id=v_fan and request_key=p_request_key;
  if found then
    if v_booking.trip_id <> p_trip_id or v_booking.passengers <> p_passengers
      or v_booking.fare is distinct from p_expected_fare
    then raise exception 'BOOKING_REQUEST_CONFLICT'; end if;
    return to_jsonb(v_booking);
  end if;

  if v_trip.status not in ('open','full') or v_trip.departure_at <= clock_timestamp()
    then raise exception 'BOOKING_CLOSED'; end if;
  if v_trip.status='full'
    or p_passengers > v_trip.seat_capacity-v_trip.booked_passengers
    then raise exception 'NOT_ENOUGH_SEATS'; end if;
  if v_trip.fare is distinct from p_expected_fare
    then raise exception 'FARE_CHANGED'; end if;

  insert into public.fanbus_bookings(
    trip_id,fan_id,request_key,passengers,fare,currency,
    origin,destination,bus_type,departure_at
  ) values (
    v_trip.id,v_fan,p_request_key,p_passengers,v_trip.fare,v_trip.currency,
    v_trip.origin,v_trip.destination,v_trip.bus_type,v_trip.departure_at
  ) returning * into v_booking;

  update public.fanbus_trips
    set booked_passengers=v_trip.booked_passengers+p_passengers,
      status=case when v_trip.booked_passengers+p_passengers=v_trip.seat_capacity
        then 'full' else 'open' end
    where id=v_trip.id;
  -- If a concurrent different-trip call reused the same user request key,
  -- the unique violation aborts this transaction; no seat increment commits.
  return to_jsonb(v_booking);
end;
$$;
revoke all on function public.fanbus_reserve(uuid,text,numeric,integer)
  from public,anon,authenticated;
grant execute on function public.fanbus_reserve(uuid,text,numeric,integer)
  to authenticated;
commit;
