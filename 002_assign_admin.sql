-- Privileged SQL editor only. Never ship an admin assignment endpoint in the app.
-- Create/verify the owner's auth account first, then replace NULL below with
-- the exact email in a SQL string literal. No password belongs in this file.
-- This intentionally fails without the owner identity; there is no default admin.
begin;
do $$
declare
  v_admin_email text := NULL;
  v_admin_id uuid;
  v_matches integer;
begin
  if v_admin_email is null or length(trim(v_admin_email)) = 0 then
    raise exception 'OWNER_IDENTITY_NOT_CONFIGURED';
  end if;
  select count(*) into v_matches from auth.users
    where lower(email)=lower(trim(v_admin_email)) and email_confirmed_at is not null;
  if v_matches <> 1 then raise exception 'ONE_VERIFIED_OWNER_ACCOUNT_REQUIRED'; end if;
  select id into v_admin_id from auth.users
    where lower(email)=lower(trim(v_admin_email)) and email_confirmed_at is not null;
  -- The singleton primary key prevents adding a second admin.
  -- No ON CONFLICT update: changing ownership requires a separately reviewed operation.
  insert into public.fanbus_admin_account(singleton,user_id) values(true,v_admin_id);
  insert into public.fanbus_admin_audit(actor_id,action,details)
    values(v_admin_id,'owner_assigned',jsonb_build_object('display_name','Bouraieb zakaria'));
end;
$$;
commit;
