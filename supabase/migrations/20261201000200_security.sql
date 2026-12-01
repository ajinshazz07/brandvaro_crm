-- =====================================================================
-- Auto Lead Pro — 2. Helpers, who-can-see-what, the leads view, RLS
--
-- Rules (from the blueprint, section 10):
--  * Helpers are small, non-recursive, SECURITY DEFINER, fixed search_path.
--  * Helpers only read user_roles / branches / profiles — never leads —
--    so a policy can never loop back on itself.
--  * The app NEVER reads the leads table directly. It reads leads_v,
--    which filters rows AND masks the phone on the server.
--  * The app NEVER writes tables directly. Every write is an rpc_ function.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Small pure helpers
-- ---------------------------------------------------------------------
create or replace function public.is_open(s public.lead_status)
returns boolean language sql immutable as $$
  select s not in ('Sale Closed', 'Lost', 'Not Interested', 'No Response', 'Invalid', 'Duplicate')
$$;

create or replace function public.ist_now()
returns timestamp language sql stable as $$ select now() at time zone 'Asia/Kolkata' $$;

create or replace function public.ist_today()
returns date language sql stable as $$ select (now() at time zone 'Asia/Kolkata')::date $$;

create or replace function public.ist_month_start()
returns timestamptz language sql stable as $$
  select date_trunc('month', now() at time zone 'Asia/Kolkata') at time zone 'Asia/Kolkata'
$$;

-- Tomorrow 10:00 IST — default retry time for "Not answered" etc.
create or replace function public.default_retry()
returns timestamptz language sql stable as $$
  select ((public.ist_today() + 1) + time '10:00') at time zone 'Asia/Kolkata'
$$;

create or replace function public.normalize_phone(p text, cc text default '91')
returns text language plpgsql immutable as $$
declare d text;
begin
  if p is null then return null; end if;
  d := regexp_replace(p, '\D', '', 'g');
  if d = '' then return null; end if;
  if left(trim(p), 1) = '+' then return '+' || d; end if;
  if left(d, 2) = '00' then return '+' || substr(d, 3); end if;
  if length(d) = 10 then return '+' || cc || d; end if;
  if length(d) = 11 and left(d, 1) = '0' then return '+' || cc || substr(d, 2); end if;
  return '+' || d;
end $$;

create or replace function public.mask_phone(p text)
returns text language sql immutable as $$
  select case when p is null then null else '••••••' || right(p, 4) end
$$;

-- Follow-up rule: future, within 12 months, between 09:00 and 19:00 IST.
-- After hours rolls to 09:00 (same morning if early, next morning if late).
create or replace function public.normalize_followup(ts timestamptz)
returns timestamptz language plpgsql stable as $$
declare t timestamp;
begin
  if ts is null then return null; end if;
  if ts <= now() then raise exception 'Follow-up time must be in the future'; end if;
  if ts > now() + interval '12 months' then raise exception 'Follow-up must be within the next 12 months'; end if;
  t := ts at time zone 'Asia/Kolkata';
  if t::time < time '09:00' then
    t := date_trunc('day', t) + time '09:00';
  elsif t::time > time '19:00' then
    t := date_trunc('day', t) + interval '1 day' + time '09:00';
  end if;
  return t at time zone 'Asia/Kolkata';
end $$;

-- ---------------------------------------------------------------------
-- Role helpers (read user_roles / branches / profiles only)
-- ---------------------------------------------------------------------
create or replace function public.me_active()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and status = 'active')
$$;

create or replace function public.is_super_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from user_roles where user_id = auth.uid() and role = 'super_admin')
$$;

create or replace function public.my_client_ids()
returns uuid[] language sql stable security definer set search_path = public as $$
  select case
    when not public.me_active() then '{}'::uuid[]
    when public.is_super_admin() then coalesce((select array_agg(id) from clients), '{}')
    else coalesce((select array_agg(distinct client_id) from user_roles
                   where user_id = auth.uid() and client_id is not null), '{}')
  end
$$;

-- Owner, BDM, client-wide area manager, super admin.
create or replace function public.can_manage_client(p_client uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.me_active() and (
    public.is_super_admin() or exists (
      select 1 from user_roles r
      where r.user_id = auth.uid() and r.client_id = p_client
        and (r.role in ('owner', 'bdm') or (r.role = 'area_manager' and r.branch_id is null))))
$$;

-- Everyone above + branch manager + area manager of that branch.
create or replace function public.can_manage_branch(p_branch uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.me_active() and (
    public.is_super_admin() or exists (
      select 1 from branches b
      join user_roles r on r.client_id = b.client_id and r.user_id = auth.uid()
      where b.id = p_branch
        and (   r.role in ('owner', 'bdm')
             or (r.role = 'area_manager' and (r.branch_id is null or r.branch_id = b.id))
             or (r.role = 'manager' and r.branch_id = b.id))))
$$;

create or replace function public.has_branch_role(p_branch uuid, p_role public.app_role)
returns boolean language sql stable security definer set search_path = public as $$
  select public.me_active() and exists (
    select 1 from user_roles
    where user_id = auth.uid() and branch_id = p_branch and role = p_role)
$$;

-- ---------------------------------------------------------------------
-- Lead-level rules. THE one place that says who sees / works a lead.
-- ---------------------------------------------------------------------
create or replace function public.can_manage_lead(l public.leads)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(case when l.branch_id is null then public.can_manage_client(l.client_id)
                       else public.can_manage_branch(l.branch_id) end, false)
$$;

create or replace function public.can_see_lead(l public.leads)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(l.deleted_at is null and public.me_active() and (
       public.can_manage_lead(l)
    or l.assigned_to = auth.uid()
    or (l.branch_id is not null and public.has_branch_role(l.branch_id, 'viewer'))
    -- head telecaller: the shared queue + closed leads of the branch
    or (l.branch_id is not null and public.has_branch_role(l.branch_id, 'head_telecaller')
        and ((l.queue_visible and l.assigned_to is null) or not public.is_open(l.status)))
    -- telecaller: the unassigned New pool, only in normal (pool) branches
    or (l.branch_id is not null and l.assigned_to is null and l.status = 'New'
        and public.has_branch_role(l.branch_id, 'telecaller')
        and exists (select 1 from branches b where b.id = l.branch_id and b.lead_handling_mode = 'pool'))
  ), false)
$$;

-- Telecallers see the phone number only once the lead is theirs.
create or replace function public.can_see_phone(l public.leads)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.can_manage_lead(l) or l.assigned_to = auth.uid(), false)
$$;

-- Log calls, update status: managers of the lead, or its assignee.
create or replace function public.can_work_lead(l public.leads)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(l.deleted_at is null and public.me_active()
     and (public.can_manage_lead(l) or l.assigned_to = auth.uid()), false)
$$;

-- ---------------------------------------------------------------------
-- The ONLY way the app reads leads.
-- Runs as the view owner (bypasses table RLS) and applies can_see_lead
-- itself, and masks the phone. Pre-filters by client for speed.
-- ---------------------------------------------------------------------
create or replace view public.leads_v with (security_barrier = true) as
select
  l.id, l.client_id, l.branch_id, b.name as branch_name,
  l.name,
  case when public.can_see_phone(l) then l.phone else public.mask_phone(l.phone) end as phone,
  public.can_see_phone(l) as phone_visible,
  case when public.can_see_phone(l) then l.email end as email,
  l.model, l.payment_type, l.source, l.campaign,
  l.status, l.temperature,
  l.assigned_to, p.full_name as assignee_name, l.assigned_at, l.assignment_type, l.queue_visible,
  l.call_attempts, l.first_response_mins, l.last_action_at, l.next_followup,
  l.converted_at, l.closed_by, l.closure_reason, l.final_remark,
  l.booking_at, l.lost_at, l.lost_reason,
  l.source_verified, l.review_reason, l.is_test,
  l.duplicate_count, l.reopen_count,
  l.created_at, l.updated_at
from public.leads l
left join public.branches b on b.id = l.branch_id
left join public.profiles p on p.id = l.assigned_to
where l.client_id = any (public.my_client_ids())
  and public.can_see_lead(l);

-- ---------------------------------------------------------------------
-- Row level security. ON for every table.
-- Lead tables get NO policies: nobody reads/writes them directly.
-- ---------------------------------------------------------------------
alter table public.clients              enable row level security;
alter table public.branches             enable row level security;
alter table public.profiles             enable row level security;
alter table public.user_roles           enable row level security;
alter table public.integration_mappings enable row level security;
alter table public.leads                enable row level security;
alter table public.lead_activity        enable row level security;
alter table public.lead_follow_ups      enable row level security;
alter table public.call_attempts        enable row level security;
alter table public.device_tokens        enable row level security;
alter table public.intake_logs          enable row level security;

create policy clients_read on public.clients for select to authenticated
  using (id = any (public.my_client_ids()));

create policy branches_read on public.branches for select to authenticated
  using (client_id = any (public.my_client_ids()));

create policy profiles_read on public.profiles for select to authenticated
  using (id = auth.uid() or exists (
    select 1 from public.user_roles r
    where r.user_id = profiles.id and r.client_id = any (public.my_client_ids())));

-- Own roles, plus roles a manager is responsible for.
create policy user_roles_read on public.user_roles for select to authenticated
  using (user_id = auth.uid()
         or (client_id is not null and public.can_manage_client(client_id))
         or (branch_id is not null and public.can_manage_branch(branch_id)));

create policy mappings_read on public.integration_mappings for select to authenticated
  using (public.can_manage_client(client_id));
