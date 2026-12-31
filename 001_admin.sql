-- FANBUS admin v1. New prefixed tables; no changes to existing app tables.
-- Run in a NEW Supabase project or a reviewed staging database first.
begin;

create table public.fanbus_admin_account (
  singleton boolean primary key default true check (singleton),
  user_id uuid not null unique references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create function public.fanbus_is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.fanbus_admin_account a
    join auth.users u on u.id = a.user_id
    where a.user_id = auth.uid() and u.email_confirmed_at is not null
  );
$$;

create function public.fanbus_is_verified_member() returns boolean
language sql stable security definer set search_path = '' as $$
  select public.fanbus_is_admin() or exists (
    select 1 from auth.users u where u.id=auth.uid() and u.phone_confirmed_at is not null and nullif(trim(u.phone),'') is not null
  );
$$;

create table public.fanbus_drivers (
  user_id uuid primary key references auth.users(id) on delete restrict,
  first_name text not null check (length(trim(first_name)) between 1 and 100),
  last_name text not null check (length(trim(last_name)) between 1 and 100),
  phone text not null check (length(trim(phone)) between 6 and 32),
  whatsapp text not null check (length(trim(whatsapp)) between 6 and 32),
  bus_year integer not null check (bus_year >= 2010 and bus_year <= extract(year from current_date)::integer),
  bus_photo_path text not null check (length(bus_photo_path) between 1 and 500),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  review_note text not null default '' check (length(review_note) <= 1000),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Private bus images. No public bucket and no client overwrite/delete policies.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('fanbus-bus-photos','fanbus-bus-photos',false,5242880,array['image/jpeg','image/png','image/webp']);
create policy fanbus_photo_insert on storage.objects for insert to authenticated
  with check (bucket_id='fanbus-bus-photos' and public.fanbus_is_verified_member() and (storage.foldername(name))[1]=auth.uid()::text);
create policy fanbus_photo_read on storage.objects for select to authenticated
  using (bucket_id='fanbus-bus-photos' and ((storage.foldername(name))[1]=auth.uid()::text or public.fanbus_is_admin()));
create table public.fanbus_subscription_prices (
  plan text primary key check (plan in ('monthly','annual')),
  amount numeric(12,2) check (amount > 0),
  currency text not null default 'DZD' check (currency = 'DZD'),
  updated_by uuid references auth.users(id),
  updated_at timestamptz not null default now()
);
insert into public.fanbus_subscription_prices(plan) values ('monthly'),('annual');

create table public.fanbus_driver_subscriptions (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null unique,
  driver_id uuid not null references public.fanbus_drivers(user_id),
  plan text not null references public.fanbus_subscription_prices(plan),
  amount_paid numeric(12,2) not null check (amount_paid > 0),
  currency text not null default 'DZD' check (currency = 'DZD'),
  starts_at timestamptz not null,
  ends_at timestamptz not null check (ends_at > starts_at),
  payment_note text not null default '' check (length(payment_note) <= 1000),
  activated_by uuid not null references auth.users(id),
  activated_at timestamptz not null default now()
);
create index on public.fanbus_driver_subscriptions(driver_id, ends_at desc);

create table public.fanbus_admin_audit (
  id bigint generated always as identity primary key,
  actor_id uuid not null references auth.users(id),
  action text not null,
  target_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

alter table public.fanbus_admin_account enable row level security;
alter table public.fanbus_drivers enable row level security;
alter table public.fanbus_subscription_prices enable row level security;
alter table public.fanbus_driver_subscriptions enable row level security;
alter table public.fanbus_admin_audit enable row level security;

-- No browser may assign admin, write prices, activate subscriptions or edit audit rows.
revoke all on table public.fanbus_admin_account, public.fanbus_drivers,
  public.fanbus_subscription_prices, public.fanbus_driver_subscriptions,
  public.fanbus_admin_audit from public, anon, authenticated;
revoke all on sequence public.fanbus_admin_audit_id_seq from anon, authenticated;

-- A user may read their own driver/subscription records, never another driver's.
grant select on public.fanbus_drivers, public.fanbus_subscription_prices,
  public.fanbus_driver_subscriptions to authenticated;
create policy fanbus_driver_read on public.fanbus_drivers for select to authenticated
  using (user_id = auth.uid() or public.fanbus_is_admin());
create policy fanbus_price_read on public.fanbus_subscription_prices for select to authenticated
  using (true);
create policy fanbus_subscription_read on public.fanbus_driver_subscriptions for select to authenticated
  using (driver_id = auth.uid() or public.fanbus_is_admin());

create function public.fanbus_require_admin() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.fanbus_is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = '42501';
  end if;
end;
$$;

-- Integration endpoint for the future mobile registration form; not wired into APK yet.
create function public.fanbus_submit_driver(
  p_first_name text, p_last_name text, p_phone text, p_whatsapp text, p_bus_year integer, p_bus_photo_path text
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED' using errcode = '42501'; end if;
  if not public.fanbus_is_verified_member() then raise exception 'PHONE_VERIFICATION_REQUIRED' using errcode='42501'; end if;
  if p_bus_photo_path is null or split_part(p_bus_photo_path,'/',1) <> auth.uid()::text
    or not exists(select 1 from storage.objects where bucket_id='fanbus-bus-photos' and name=p_bus_photo_path) then
    raise exception 'INVALID_BUS_PHOTO';
  end if;
  insert into public.fanbus_drivers(user_id,first_name,last_name,phone,whatsapp,bus_year,bus_photo_path)
  values(auth.uid(),trim(p_first_name),trim(p_last_name),trim(p_phone),trim(p_whatsapp),p_bus_year,p_bus_photo_path);
  -- No client status parameter; all submissions start pending. Duplicate submissions fail.
end;
$$;

create function public.fanbus_review_driver(p_driver_id uuid, p_status text, p_note text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare v_before text;
begin
  perform public.fanbus_require_admin();
  if p_status is null or p_status not in ('approved','rejected') then raise exception 'INVALID_STATUS'; end if;
  if p_note is null or length(p_note) > 1000 then raise exception 'INVALID_NOTE'; end if;
  select status into v_before from public.fanbus_drivers where user_id = p_driver_id for update;
  if not found then raise exception 'DRIVER_NOT_FOUND'; end if;
  update public.fanbus_drivers set status=p_status, review_note=p_note,
    reviewed_by=auth.uid(), reviewed_at=now(), updated_at=now() where user_id=p_driver_id;
  insert into public.fanbus_admin_audit(actor_id,action,target_id,details)
    values(auth.uid(),'driver_review',p_driver_id,jsonb_build_object('before',v_before,'after',p_status,'note',p_note));
end;
$$;

create function public.fanbus_set_prices(p_monthly numeric, p_annual numeric)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.fanbus_require_admin();
  if p_monthly is null or p_annual is null or p_monthly <= 0 or p_annual <= 0
    or p_monthly >= 10000000000 or p_annual >= 10000000000
    or p_monthly <> round(p_monthly,2) or p_annual <> round(p_annual,2) then
    raise exception 'INVALID_PRICE';
  end if;
  update public.fanbus_subscription_prices set
    amount=case plan when 'monthly' then p_monthly else p_annual end,
    updated_by=auth.uid(), updated_at=now();
  insert into public.fanbus_admin_audit(actor_id,action,details)
    values(auth.uid(),'prices_updated',jsonb_build_object('monthly',p_monthly,'annual',p_annual,'currency','DZD'));
end;
$$;

create function public.fanbus_activate_subscription(
  p_driver_id uuid, p_plan text, p_expected_amount numeric,
  p_payment_verified boolean, p_request_id uuid, p_payment_note text default ''
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_status text;
  v_price numeric;
  v_existing public.fanbus_driver_subscriptions%rowtype;
  v_id uuid;
begin
  perform public.fanbus_require_admin();
  if p_payment_verified is distinct from true then raise exception 'VERIFY_PAYMENT_FIRST'; end if;
  if p_plan is null or p_plan not in ('monthly','annual') or p_request_id is null then raise exception 'INVALID_REQUEST'; end if;
  if p_payment_note is null or length(p_payment_note)>1000 then raise exception 'INVALID_NOTE'; end if;
  select status into v_status from public.fanbus_drivers where user_id=p_driver_id for update;
  if not found then raise exception 'DRIVER_NOT_FOUND'; end if;
  select * into v_existing from public.fanbus_driver_subscriptions where request_id=p_request_id;
  if found then
    if v_existing.driver_id <> p_driver_id or v_existing.plan <> p_plan
      or v_existing.amount_paid is distinct from p_expected_amount
      or v_existing.payment_note is distinct from p_payment_note then raise exception 'REQUEST_CONFLICT'; end if;
    return v_existing.id;
  end if;
  if v_status <> 'approved' then raise exception 'DRIVER_NOT_APPROVED'; end if;
  -- Renewal/overlap policy is not approved yet: fail closed rather than extend or overwrite.
  if exists(select 1 from public.fanbus_driver_subscriptions where driver_id=p_driver_id and ends_at>now()) then
    raise exception 'ACTIVE_SUBSCRIPTION_EXISTS';
  end if;
  select amount into v_price from public.fanbus_subscription_prices where plan=p_plan for share;
  if v_price is null then raise exception 'PRICE_NOT_CONFIGURED'; end if;
  if p_expected_amount is distinct from v_price then raise exception 'PRICE_CHANGED'; end if;
  insert into public.fanbus_driver_subscriptions(request_id,driver_id,plan,amount_paid,starts_at,ends_at,payment_note,activated_by)
    values(p_request_id,p_driver_id,p_plan,v_price,now(),
      now()+case p_plan when 'monthly' then interval '1 month' else interval '1 year' end,
      p_payment_note,auth.uid()) returning id into v_id;
  insert into public.fanbus_admin_audit(actor_id,action,target_id,details)
    values(auth.uid(),'subscription_activated',p_driver_id,
      jsonb_build_object('subscription_id',v_id,'plan',p_plan,'amount',v_price,'channel','BaridiMob; WhatsApp receipt; manual verification'));
  return v_id;
end;
$$;

create function public.fanbus_admin_drivers(p_page integer default 0, p_status text default 'all')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_rows jsonb; v_count bigint;
begin
  perform public.fanbus_require_admin();
  if p_page is null or p_page < 0 or p_page > 1000000 or p_status is null
    or p_status not in ('all','pending','approved','rejected') then raise exception 'INVALID_FILTER'; end if;
  select count(*) into v_count from public.fanbus_drivers d where p_status='all' or d.status=p_status;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.user_id),'[]'::jsonb) into v_rows from (
    select d.*, s.ends_at as subscription_ends_at, s.plan as subscription_plan,
      coalesce(s.ends_at>now(),false) as subscription_active
    from public.fanbus_drivers d
    left join lateral (
      select ends_at,plan from public.fanbus_driver_subscriptions where driver_id=d.user_id order by ends_at desc limit 1
    ) s on true
    where p_status='all' or d.status=p_status
    order by d.created_at desc,d.user_id limit 50 offset (p_page::bigint*50)
  ) x;
  return jsonb_build_object('rows',v_rows,'total',v_count,'page',p_page,'pageSize',50);
end;
$$;

create function public.fanbus_admin_audit_page(p_page integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_rows jsonb; v_count bigint;
begin
  perform public.fanbus_require_admin();
  if p_page is null or p_page<0 or p_page>1000000 then raise exception 'INVALID_PAGE'; end if;
  select count(*) into v_count from public.fanbus_admin_audit;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc),'[]'::jsonb) into v_rows
    from (select * from public.fanbus_admin_audit order by id desc limit 50 offset (p_page::bigint*50)) x;
  return jsonb_build_object('rows',v_rows,'total',v_count,'page',p_page,'pageSize',50);
end;
$$;

-- PostgreSQL grants EXECUTE to PUBLIC by default; remove it explicitly for every function.
revoke all on function public.fanbus_is_verified_member() from public, anon, authenticated;
grant execute on function public.fanbus_is_verified_member() to authenticated;
revoke all on function public.fanbus_is_admin() from public, anon, authenticated;
revoke all on function public.fanbus_require_admin() from public, anon, authenticated;
revoke all on function public.fanbus_submit_driver(text,text,text,text,integer,text) from public, anon, authenticated;
revoke all on function public.fanbus_review_driver(uuid,text,text) from public, anon, authenticated;
revoke all on function public.fanbus_set_prices(numeric,numeric) from public, anon, authenticated;
revoke all on function public.fanbus_activate_subscription(uuid,text,numeric,boolean,uuid,text) from public, anon, authenticated;
revoke all on function public.fanbus_admin_drivers(integer,text) from public, anon, authenticated;
revoke all on function public.fanbus_admin_audit_page(integer) from public, anon, authenticated;
grant execute on function public.fanbus_is_admin(), public.fanbus_submit_driver(text,text,text,text,integer,text),
  public.fanbus_review_driver(uuid,text,text), public.fanbus_set_prices(numeric,numeric),
  public.fanbus_activate_subscription(uuid,text,numeric,boolean,uuid,text),
  public.fanbus_admin_drivers(integer,text), public.fanbus_admin_audit_page(integer) to authenticated;
commit;
