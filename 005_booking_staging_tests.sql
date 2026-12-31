-- NOT EXECUTED. Fresh STAGING only, after 001_admin.sql + 004_trip_booking_capacity.sql.
-- All synthetic users/trips/bookings roll back. These are sequential SQL tests,
-- NOT a concurrency or real HTTP identity test. No real subscription prices used.
begin;
create function pg_temp.check_booking(p_value boolean,p_label text) returns void
language plpgsql as $$ begin
  if p_value is distinct from true then raise exception 'TEST_FAILED: %',p_label; end if;
end; $$;
create function pg_temp.booking_error(p_sql text,p_expected text) returns void
language plpgsql as $$
declare v_caught boolean := false;
begin
  begin execute p_sql;
  exception when others then
    if position(p_expected in sqlerrm)=0 then raise; end if;
    v_caught := true;
  end;
  if not v_caught then raise exception 'TEST_FAILED: expected %',p_expected; end if;
end; $$;

insert into auth.users(id,email,email_confirmed_at,phone,phone_confirmed_at) values
('00000000-0000-4000-8000-000000000c01','driver-booking@fanbus.invalid',now(),'+12025550101',now()),
('00000000-0000-4000-8000-000000000c02','fan-one@fanbus.invalid',now(),'+12025550102',now()),
('00000000-0000-4000-8000-000000000c03','fan-two@fanbus.invalid',now(),'+12025550103',now());
insert into public.fanbus_drivers(user_id,first_name,last_name,phone,whatsapp,bus_year,bus_photo_path,status)
values('00000000-0000-4000-8000-000000000c01','Synthetic','Driver','0550000000','0550000000',2010,'00000000-0000-4000-8000-000000000c01/synthetic.jpg','approved');

-- 39 is a synthetic preloaded counter to exercise the final seat without
-- creating 39 real people. It is NOT a production data migration.
insert into public.fanbus_trips(id,driver_id,origin,destination,bus_type,bus_year,departure_at,seat_capacity,booked_passengers,fare,status) values
('00000000-0000-4000-8000-000000000d01','00000000-0000-4000-8000-000000000c01','Test origin','Test destination','Test bus',2010,now()+interval '1 day',40,39,100,'open'),
('00000000-0000-4000-8000-000000000d02','00000000-0000-4000-8000-000000000c01','Test origin','Test destination','Test bus',2020,now()+interval '1 day',50,40,100,'open'),
('00000000-0000-4000-8000-000000000d03','00000000-0000-4000-8000-000000000c01','Private draft','Private draft','Test bus',2020,now()+interval '1 day',30,0,100,'draft'),
('00000000-0000-4000-8000-000000000d04','00000000-0000-4000-8000-000000000c01','Past trip','Past trip','Test bus',2020,now()-interval '1 day',40,0,100,'open');

set local role anon;
select pg_temp.booking_error('select public.fanbus_reserve(''00000000-0000-4000-8000-000000000d01'',''anon'',100,1)','permission denied');
reset role;

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000c02","role":"authenticated"}',true);
select pg_temp.check_booking((select count(*)=2 from public.fanbus_trips),'fan sees only upcoming published trips');
select pg_temp.booking_error('update public.fanbus_trips set booked_passengers=0','permission denied');
select pg_temp.booking_error('insert into public.fanbus_bookings default values','permission denied');
select pg_temp.booking_error('select public.fanbus_reserve(''00000000-0000-4000-8000-000000000d03'',''draft'',100,1)','BOOKING_CLOSED');
select pg_temp.booking_error('select public.fanbus_reserve(''00000000-0000-4000-8000-000000000d04'',''past'',100,1)','BOOKING_CLOSED');
select pg_temp.booking_error('select public.fanbus_reserve(''00000000-0000-4000-8000-000000000d01'',''zero'',100,0)','INVALID_BOOKING_REQUEST');
select pg_temp.booking_error('select public.fanbus_reserve(''00000000-0000-4000-8000-000000000d01'',''negative'',100,-1)','INVALID_BOOKING_REQUEST');
select pg_temp.booking_error('select public.fanbus_reserve(''00000000-0000-4000-8000-000000000d01'',''fare-changed'',99,1)','FARE_CHANGED');
select pg_temp.check_booking((select booked_passengers=39 from public.fanbus_trips where id='00000000-0000-4000-8000-000000000d01'),'bad fare leaves count unchanged');
select pg_temp.booking_error('select public.fanbus_reserve(''00000000-0000-4000-8000-000000000d01'',''too-many'',100,2)','NOT_ENOUGH_SEATS');

select public.fanbus_reserve('00000000-0000-4000-8000-000000000d01','last-seat',100,1);
select pg_temp.check_booking((select booked_passengers=40 and status='full' from public.fanbus_trips where id='00000000-0000-4000-8000-000000000d01'),'40 of 40 automatically closes');
select pg_temp.check_booking((select count(*)=1 from public.fanbus_bookings),'one booking recorded');
select public.fanbus_reserve('00000000-0000-4000-8000-000000000d01','last-seat',100,1);
select pg_temp.check_booking((select count(*)=1 from public.fanbus_bookings),'same-key retry does not add another passenger');
select pg_temp.booking_error('select public.fanbus_reserve(''00000000-0000-4000-8000-000000000d01'',''last-seat'',100,2)','BOOKING_REQUEST_CONFLICT');
select pg_temp.booking_error('select public.fanbus_reserve(''00000000-0000-4000-8000-000000000d02'',''last-seat'',100,1)','BOOKING_REQUEST_CONFLICT');
select pg_temp.check_booking((select fare=100 and total=100 and passengers=1 from public.fanbus_bookings limit 1),'server price snapshot and total');

select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000c03","role":"authenticated"}',true);
select pg_temp.check_booking((select count(*)=0 from public.fanbus_bookings),'other fan cannot read first fan booking');
select pg_temp.booking_error('select public.fanbus_reserve(''00000000-0000-4000-8000-000000000d01'',''passenger41'',100,1)','NOT_ENOUGH_SEATS');
select pg_temp.check_booking((select booked_passengers=40 from public.fanbus_trips where id='00000000-0000-4000-8000-000000000d01'),'passenger41 not counted');
select public.fanbus_reserve('00000000-0000-4000-8000-000000000d02','different-capacity',100,1);
select pg_temp.check_booking((select booked_passengers=41 and status='open' from public.fanbus_trips where id='00000000-0000-4000-8000-000000000d02'),'50 seat bus stays open after passenger41');

reset role;
update public.fanbus_trips set status='closed' where id='00000000-0000-4000-8000-000000000d01';
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000c02","role":"authenticated"}',true);
select pg_temp.check_booking((select origin='Test origin' and destination='Test destination' from public.fanbus_bookings where request_key='last-seat'),'own booking snapshot survives trip closure');
select public.fanbus_reserve('00000000-0000-4000-8000-000000000d01','last-seat',100,1);
reset role;
rollback;
