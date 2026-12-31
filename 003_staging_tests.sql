-- NOT EXECUTED IN THIS WORKSPACE. Run only in a fresh STAGING Supabase project
-- after 001_admin.sql and BEFORE assigning the real owner. Everything rolls back.
-- This tests PostgreSQL/RLS logic using privileged session claim simulation.
-- It is NOT a real authentication, network, browser or payment integration test.
begin;
create function pg_temp.expect_error(p_sql text, p_expected text) returns void
language plpgsql as $$
declare v_caught boolean := false;
begin
  begin execute p_sql;
  exception when others then
    if position(p_expected in sqlerrm)=0 then raise; end if;
    v_caught := true;
  end;
  if not v_caught then raise exception 'TEST_FAILED: expected %',p_expected; end if;
end;
$$;
create function pg_temp.assert_true(p_value boolean,p_label text) returns void
language plpgsql as $$ begin
  if p_value is distinct from true then raise exception 'TEST_FAILED: %',p_label; end if;
end; $$;

insert into auth.users(id,email,email_confirmed_at,phone,phone_confirmed_at) values
('00000000-0000-4000-8000-000000000a01','admin@fanbus.invalid',now(),'+12025550101',now()),
('00000000-0000-4000-8000-000000000a02','driver@fanbus.invalid',now(),'+12025550102',now()),
('00000000-0000-4000-8000-000000000a03','other@fanbus.invalid',now(),'+12025550103',now());
insert into public.fanbus_admin_account(singleton,user_id)
values(true,'00000000-0000-4000-8000-000000000a01');
insert into storage.objects(bucket_id,name) values
('fanbus-bus-photos','00000000-0000-4000-8000-000000000a02/bus.jpg');

set local role anon;
select pg_temp.expect_error('select public.fanbus_is_admin()','permission denied');
select pg_temp.expect_error('select public.fanbus_set_prices(1,2)','permission denied');
reset role;

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000a02","role":"authenticated"}',true);
select pg_temp.assert_true(not public.fanbus_is_admin(),'driver not admin');
select pg_temp.expect_error('select public.fanbus_set_prices(1,2)','ADMIN_REQUIRED');
select pg_temp.expect_error('select public.fanbus_admin_drivers(0,''all'')','ADMIN_REQUIRED');
select pg_temp.expect_error('select public.fanbus_admin_audit_page(0)','ADMIN_REQUIRED');
select pg_temp.expect_error('insert into public.fanbus_admin_account(singleton,user_id) values(true,auth.uid())','permission denied');
select pg_temp.expect_error('select public.fanbus_submit_driver(''A'',''B'',''0550000000'',''0550000000'',2009,''00000000-0000-4000-8000-000000000a02/bus.jpg'')','check constraint');
select public.fanbus_submit_driver('A','B','0550000000','0550000000',2010,'00000000-0000-4000-8000-000000000a02/bus.jpg');
select pg_temp.assert_true((select status='pending' from public.fanbus_drivers where user_id=auth.uid()),'driver starts pending');
select pg_temp.expect_error('update public.fanbus_drivers set status=''approved'' where user_id=auth.uid()','permission denied');
select pg_temp.expect_error('insert into public.fanbus_subscription_prices(plan,amount) values(''monthly'',1)','permission denied');

select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000a03","role":"authenticated"}',true);
select pg_temp.assert_true((select count(*)=0 from public.fanbus_drivers),'other user cannot read driver');
select pg_temp.expect_error('select public.fanbus_review_driver(''00000000-0000-4000-8000-000000000a02'',''approved'','''')','ADMIN_REQUIRED');
select pg_temp.assert_true((select count(*)=0 from storage.objects where bucket_id='' || 'fanbus-bus-photos'),'other user cannot read photo');

select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000a01","role":"authenticated"}',true);
select pg_temp.assert_true(public.fanbus_is_admin(),'owner is admin');
select pg_temp.assert_true((select count(*)=1 from public.fanbus_drivers),'admin sees driver');
select pg_temp.assert_true((select amount is null from public.fanbus_subscription_prices where plan='monthly'),'no default price');
select public.fanbus_review_driver('00000000-0000-4000-8000-000000000a02','approved','staging test');
select pg_temp.expect_error('select public.fanbus_set_prices(0,2)','INVALID_PRICE');
select public.fanbus_set_prices(100,1000); -- Synthetic test amounts, NOT approved production prices.
select pg_temp.expect_error('select public.fanbus_activate_subscription(''00000000-0000-4000-8000-000000000a02'',''monthly'',100,false,''00000000-0000-4000-8000-000000000b01'','''')','VERIFY_PAYMENT_FIRST');
select pg_temp.expect_error('select public.fanbus_activate_subscription(''00000000-0000-4000-8000-000000000a02'',''monthly'',99,true,''00000000-0000-4000-8000-000000000b01'','''')','PRICE_CHANGED');
select public.fanbus_activate_subscription('00000000-0000-4000-8000-000000000a02','monthly',100,true,'00000000-0000-4000-8000-000000000b01','staging only');
select public.fanbus_activate_subscription('00000000-0000-4000-8000-000000000a02','monthly',100,true,'00000000-0000-4000-8000-000000000b01','staging only');
select pg_temp.assert_true((select count(*)=1 from public.fanbus_driver_subscriptions),'retry is idempotent');
select pg_temp.expect_error('select public.fanbus_activate_subscription(''00000000-0000-4000-8000-000000000a02'',''annual'',1000,true,''00000000-0000-4000-8000-000000000b02'','''')','ACTIVE_SUBSCRIPTION_EXISTS');
select public.fanbus_set_prices(150,1500);
select pg_temp.assert_true((select amount_paid=100 from public.fanbus_driver_subscriptions limit 1),'paid record preserved');
select pg_temp.assert_true((public.fanbus_admin_drivers(0,'approved')->>'total')::integer=1,'page total');
select pg_temp.assert_true((public.fanbus_admin_audit_page(0)->>'total')::integer=4,'audit rows');
reset role;
select pg_temp.expect_error('insert into public.fanbus_admin_account(singleton,user_id) values(true,''00000000-0000-4000-8000-000000000a03'')','duplicate key');
rollback;
