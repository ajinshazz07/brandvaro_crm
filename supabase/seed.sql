-- =====================================================================
-- Test data. NEVER real customer data (blueprint section 10).
-- Run in the SQL editor of a DEVELOPMENT project after the migrations.
-- =====================================================================

-- A dealership with two branches: one normal pool branch,
-- one head-telecaller branch.
insert into public.clients (id, name, webhook_secret_hash) values
  ('11111111-1111-1111-1111-111111111111', 'Demo Motors',
   encode(digest('demo-secret-change-me', 'sha256'), 'hex'));

insert into public.branches (id, client_id, name, city, branch_code, aliases, lead_handling_mode) values
  ('22222222-2222-2222-2222-222222222221', '11111111-1111-1111-1111-111111111111',
   'Kochi', 'Kochi', 'KOC', '{kochi,ernakulam}', 'pool'),
  ('22222222-2222-2222-2222-222222222222', '11111111-1111-1111-1111-111111111111',
   'Thrissur', 'Thrissur', 'TCR', '{thrissur,trichur}', 'head_telecaller');

-- Sample leads through the real intake path.
select public.intake_lead('11111111-1111-1111-1111-111111111111',
  jsonb_build_object('name', n, 'phone', p, 'model', m, 'source', 'Facebook', 'branch_code', bc))
from (values
  ('Arun Kumar',   '9876500001', 'Activa 6G',  'KOC'),
  ('Meera Nair',   '9876500002', 'Shine 100',  'KOC'),
  ('Rahul Menon',  '9876500003', 'Unicorn',    'KOC'),
  ('Divya Thomas', '9876500004', 'Dio',        'TCR'),
  ('Joseph Varghese', '9876500005', 'SP 125',  'TCR'),
  ('No Branch Guy','9876500006', 'Activa',     'XYZ')     -- lands in "Needs routing"
) as t(n, p, m, bc);

-- ---------------------------------------------------------------------
-- STAFF: create each user first in Dashboard → Authentication → Add user
-- (email + password, "Auto confirm"). The profile row is created
-- automatically. Then give roles with this helper:
-- ---------------------------------------------------------------------
create or replace function public.dev_grant_role(p_email text, p_role public.app_role, p_branch_code text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_user uuid; v_client uuid := '11111111-1111-1111-1111-111111111111'; v_branch uuid;
begin
  select id into v_user from auth.users where email = p_email;
  if v_user is null then raise exception 'Create the auth user % first', p_email; end if;
  if p_branch_code is not null then
    select id into v_branch from branches where client_id = v_client and branch_code = p_branch_code;
  end if;
  insert into user_roles (user_id, role, client_id, branch_id)
  values (v_user, p_role,
          case when p_role = 'super_admin' then null else v_client end,
          v_branch);
end $$;
revoke execute on function public.dev_grant_role(text, public.app_role, text) from public, anon, authenticated;

-- Example (run after creating these users in Authentication):
-- select dev_grant_role('owner@demo.test',     'owner');
-- select dev_grant_role('manager@demo.test',   'manager',         'KOC');
-- select dev_grant_role('tele1@demo.test',     'telecaller',      'KOC');
-- select dev_grant_role('tele2@demo.test',     'telecaller',      'KOC');
-- select dev_grant_role('headtc@demo.test',    'head_telecaller', 'TCR');
-- select dev_grant_role('tele3@demo.test',     'telecaller',      'TCR');
