-- FANBUS r3 source only. NOT EXECUTED. Reviewed staging after001.
-- Manual BaridiMob transfer / manual WhatsApp receipt / manual activation.
begin;
create table public.fanbus_payment_settings (
  singleton boolean primary key default true check(singleton),
  baridimob_instructions text check(baridimob_instructions is null or length(trim(baridimob_instructions)) between 1 and 2000),
  whatsapp_phone text check(whatsapp_phone is null or whatsapp_phone ~ '^\+[1-9][0-9]{7,14}$'),
  version integer not null default 0 check(version>=0),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id),
  check((baridimob_instructions is null)=(whatsapp_phone is null))
);
insert into public.fanbus_payment_settings(singleton) values(true);
alter table public.fanbus_payment_settings enable row level security;
revoke all on public.fanbus_payment_settings from public,anon,authenticated;
grant select(singleton,baridimob_instructions,whatsapp_phone,version,updated_at) on public.fanbus_payment_settings to authenticated;
create policy fanbus_payment_settings_read on public.fanbus_payment_settings for select to authenticated using(
  public.fanbus_is_verified_member() and (public.fanbus_is_admin() or exists(
    select 1 from public.fanbus_drivers d where d.user_id=auth.uid()
  ))
);
create function public.fanbus_set_payment_settings(p_instructions text,p_whatsapp text,p_expected_version integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_row public.fanbus_payment_settings%rowtype;
  v_text text := nullif(trim(p_instructions),'');
  v_phone text := nullif(trim(p_whatsapp),'');
begin
  perform public.fanbus_require_admin();
  if p_expected_version is null or p_expected_version<0 or (v_text is null)<>(v_phone is null)
    or (v_text is not null and length(v_text)>2000)
    or (v_phone is not null and v_phone !~ '^\+[1-9][0-9]{7,14}$')
  then raise exception 'INVALID_PAYMENT_SETTINGS'; end if;
  select * into v_row from public.fanbus_payment_settings where singleton for update;
  if not found then raise exception 'PAYMENT_SETTINGS_NOT_CONFIGURED'; end if;
  if v_row.version<>p_expected_version then raise exception 'PAYMENT_SETTINGS_CHANGED'; end if;
  update public.fanbus_payment_settings set baridimob_instructions=v_text,whatsapp_phone=v_phone,
    version=version+1,updated_at=clock_timestamp(),updated_by=auth.uid() where singleton returning * into v_row;
  -- Do not duplicate bank/payment contact details in the audit history.
  insert into public.fanbus_admin_audit(actor_id,action,details)
    values(auth.uid(),'payment_settings_updated',jsonb_build_object('configured',v_text is not null,'version',v_row.version));
  return jsonb_build_object('version',v_row.version,'updated_at',v_row.updated_at);
end;
$$;
revoke all on function public.fanbus_set_payment_settings(text,text,integer) from public,anon,authenticated;
grant execute on function public.fanbus_set_payment_settings(text,text,integer) to authenticated;
commit;
