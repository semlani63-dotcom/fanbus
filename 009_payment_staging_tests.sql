-- NOT EXECUTED. Fresh STAGING only after001 and008, before assigning a real owner.
-- Privileged SQL claim simulation, not real Auth/HTTP/RLS integration proof.
-- Synthetic contact only, no bank account or transfer. Everything rolls back.
begin;
create function pg_temp.payment_assert(p_value boolean,p_label text) returns void language plpgsql as $$ begin
  if p_value is distinct from true then raise exception 'TEST_FAILED: %',p_label; end if;
end; $$;
create function pg_temp.payment_error(p_sql text,p_expected text) returns void language plpgsql as $$
declare caught boolean:=false;
begin
  begin execute p_sql;
  exception when others then
    if position(p_expected in sqlerrm)=0 then raise; end if;
    caught:=true;
  end;
  if not caught then raise exception 'TEST_FAILED: expected %',p_expected; end if;
end; $$;
insert into auth.users(id,email,email_confirmed_at,phone,phone_confirmed_at) values
('00000000-0000-4000-8000-000000000f01','settings-admin@fanbus.invalid',now(),null,null),
('00000000-0000-4000-8000-000000000f02','settings-driver@fanbus.invalid',now(),'+12025550102',now()),
('00000000-0000-4000-8000-000000000f03','settings-fan@fanbus.invalid',now(),'+12025550103',now());
insert into public.fanbus_admin_account(singleton,user_id) values(true,'00000000-0000-4000-8000-000000000f01');
insert into public.fanbus_drivers(user_id,first_name,last_name,phone,whatsapp,bus_year,bus_photo_path,status)
values('00000000-0000-4000-8000-000000000f02','Synthetic','Driver','0550000000','0550000000',2010,'00000000-0000-4000-8000-000000000f02/test.jpg','approved');

set local role anon;
select pg_temp.payment_error('select version from public.fanbus_payment_settings','permission denied');
select pg_temp.payment_error('select public.fanbus_set_payment_settings(''TEST'',''+12025550199'',0)','permission denied');
reset role;
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000f03","role":"authenticated"}',true);
select pg_temp.payment_assert((select count(*)=0 from (select version from public.fanbus_payment_settings) x),'supporter without driver profile cannot read transfer details');
select pg_temp.payment_error('select public.fanbus_set_payment_settings(''TEST'',''+12025550199'',0)','ADMIN_REQUIRED');
select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000f02","role":"authenticated"}',true);
select pg_temp.payment_assert((select version=0 and baridimob_instructions is null and whatsapp_phone is null from public.fanbus_payment_settings),'no invented initial destination');
select pg_temp.payment_error('update public.fanbus_payment_settings set whatsapp_phone=''+12025550199''','permission denied');
select pg_temp.payment_error('select public.fanbus_set_payment_settings(''TEST'',''+12025550199'',0)','ADMIN_REQUIRED');
select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000f01","role":"authenticated"}',true);
select pg_temp.payment_error('select public.fanbus_set_payment_settings(''TEST'','''',0)','INVALID_PAYMENT_SETTINGS');
select pg_temp.payment_error('select public.fanbus_set_payment_settings(''TEST'',''not-a-phone'',0)','INVALID_PAYMENT_SETTINGS');
select public.fanbus_set_payment_settings('STAGING ONLY, DO NOT PAY','+12025550199',0);
select pg_temp.payment_assert((select version=1 from public.fanbus_payment_settings),'version advances after save');
select pg_temp.payment_error('select public.fanbus_set_payment_settings(''STALE'',''+12025550199'',0)','PAYMENT_SETTINGS_CHANGED');
select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000f02","role":"authenticated"}',true);
select pg_temp.payment_assert((select baridimob_instructions='STAGING ONLY, DO NOT PAY' and whatsapp_phone='+12025550199' from public.fanbus_payment_settings),'driver reads operator-published data');
select set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000f01","role":"authenticated"}',true);
select public.fanbus_set_payment_settings('','',1);
select pg_temp.payment_assert((select version=2 and baridimob_instructions is null and whatsapp_phone is null from public.fanbus_payment_settings),'explicit clearing removes both destinations');
reset role;
select pg_temp.payment_assert((select count(*)=0 from public.fanbus_driver_subscriptions where driver_id='00000000-0000-4000-8000-000000000f02'),'saving instructions never activates subscription');
select pg_temp.payment_assert((select bool_and(not(details ? 'baridimob_instructions') and not(details ? 'whatsapp_phone')) from public.fanbus_admin_audit where action='payment_settings_updated'),'audit does not duplicate payment contact values');
rollback;
