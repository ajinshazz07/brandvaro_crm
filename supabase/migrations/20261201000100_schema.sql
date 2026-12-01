-- =====================================================================
-- Auto Lead Pro — 1. Core schema (cleaned version of the 69-table app)
-- One assignee column, one follow-up column, no mirror columns.
-- Store time in UTC, show in Asia/Kolkata.
-- =====================================================================

create extension if not exists pgcrypto;

create type public.app_role as enum (
  'super_admin', 'bdm', 'owner', 'area_manager',
  'manager', 'head_telecaller', 'telecaller', 'viewer'
);

create type public.lead_status as enum (
  'New', 'Contacted', 'Follow-up', 'Hot', 'Warm', 'Cold',
  'Test Drive Scheduled', 'Test Drive Completed', 'Booking',
  'Sale Closed', 'Lost', 'Not Interested', 'No Response', 'Invalid', 'Duplicate'
);

create type public.lead_temperature as enum ('Hot', 'Warm', 'Cold');
create type public.entity_status    as enum ('active', 'inactive', 'archived');

-- ---------------------------------------------------------------------
-- Tenants
-- ---------------------------------------------------------------------
create table public.clients (
  id                    uuid primary key default gen_random_uuid(),
  name                  text not null,
  default_country_code  text not null default '91',
  status                public.entity_status not null default 'active',
  webhook_secret_hash   text,            -- sha256 hex of the intake secret. Never the secret itself.
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

create table public.branches (
  id                  uuid primary key default gen_random_uuid(),
  client_id           uuid not null references public.clients(id) on delete cascade,
  name                text not null,
  city                text,
  branch_code         text,
  aliases             text[] not null default '{}',
  lead_handling_mode  text not null default 'pool'
                      check (lead_handling_mode in ('pool', 'head_telecaller')),
  status              public.entity_status not null default 'active',
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);
create unique index branches_code_unique on public.branches (client_id, lower(branch_code))
  where branch_code is not null;
create index branches_client on public.branches (client_id);

-- ---------------------------------------------------------------------
-- Staff and access
-- One table for every role. BDMs get one 'bdm' row per client.
-- Area managers: client_id + optional branch_id (no branch = whole client).
-- ---------------------------------------------------------------------
create table public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  full_name   text not null default '',
  phone       text,
  status      public.entity_status not null default 'active',
  created_at  timestamptz not null default now()
);

create table public.user_roles (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles(id) on delete cascade,
  role        public.app_role not null,
  client_id   uuid references public.clients(id) on delete cascade,
  branch_id   uuid references public.branches(id) on delete cascade,
  created_at  timestamptz not null default now(),
  constraint role_scope_ok check (
       (role = 'super_admin' and client_id is null and branch_id is null)
    or (role in ('bdm', 'owner') and client_id is not null and branch_id is null)
    or (role = 'area_manager' and client_id is not null)
    or (role in ('manager', 'head_telecaller', 'telecaller', 'viewer')
        and client_id is not null and branch_id is not null)
  )
);
create unique index user_roles_unique on public.user_roles (
  user_id, role,
  coalesce(client_id, '00000000-0000-0000-0000-000000000000'::uuid),
  coalesce(branch_id, '00000000-0000-0000-0000-000000000000'::uuid)
);
create index user_roles_user   on public.user_roles (user_id);
create index user_roles_branch on public.user_roles (branch_id, role);

-- Create a profile automatically when an auth user is created.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email, '@', 1)))
  on conflict (id) do nothing;
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------
-- Intake mapping: Meta form / page -> branch
-- ---------------------------------------------------------------------
create table public.integration_mappings (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients(id) on delete cascade,
  branch_id   uuid not null references public.branches(id) on delete cascade,
  form_id     text,
  page_id     text,
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  check (form_id is not null or page_id is not null)
);
create unique index mappings_form_unique on public.integration_mappings (client_id, form_id)
  where form_id is not null and active;
create unique index mappings_page_unique on public.integration_mappings (client_id, page_id)
  where form_id is null and page_id is not null and active;

-- ---------------------------------------------------------------------
-- Leads
-- ---------------------------------------------------------------------
create table public.leads (
  id                   uuid primary key default gen_random_uuid(),
  client_id            uuid not null references public.clients(id) on delete cascade,
  branch_id            uuid references public.branches(id) on delete set null,  -- NULL = "Needs routing"

  -- customer
  name                 text not null default 'Unknown',
  phone                text,                 -- normalised (+919876543210). NULL = missing. Never a fake number.
  email                text,
  model                text,
  payment_type         text,

  -- source
  source               text not null default 'Manual',
  campaign             text,
  meta_lead_id         text,
  page_id              text,
  form_id              text,
  ad_id                text,
  raw_payload          jsonb,

  -- lifecycle
  status               public.lead_status not null default 'New',
  temperature          public.lead_temperature,

  -- ownership: ONE assignee column
  assigned_to          uuid references public.profiles(id),
  assigned_at          timestamptz,
  assignment_type      text check (assignment_type in ('picked', 'assigned', 'self_added')),
  queue_visible        boolean not null default false,   -- shared queue in head-telecaller branches

  -- work
  call_attempts        int not null default 0,
  first_response_mins  int,
  last_action_at       timestamptz,
  next_followup        timestamptz,                       -- ONE follow-up column
  call_lock_by         uuid,
  call_lock_until      timestamptz,

  -- closing (stamped only by the server)
  converted_at         timestamptz,
  closed_by            uuid references public.profiles(id),
  closure_reason       text,
  final_remark         text,
  booking_at           timestamptz,
  lost_at              timestamptz,
  lost_by              uuid references public.profiles(id),
  lost_reason          text,

  -- quality
  source_verified      boolean not null default true,
  review_reason        text,
  is_test              boolean not null default false,

  -- re-enquiry
  duplicate_count      int not null default 0,
  reopen_count         int not null default 0,
  last_reenquiry_at    timestamptz,

  deleted_at           timestamptz,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);

create unique index leads_meta_unique   on public.leads (client_id, meta_lead_id) where meta_lead_id is not null;
create index leads_phone                on public.leads (client_id, phone) where deleted_at is null;
create index leads_branch_status        on public.leads (branch_id, status) where deleted_at is null;
create index leads_assignee_status      on public.leads (assigned_to, status) where deleted_at is null;
create index leads_branch_followup      on public.leads (branch_id, next_followup) where next_followup is not null;
create index leads_client_created       on public.leads (client_id, created_at desc);
create index leads_client_converted     on public.leads (client_id, converted_at) where converted_at is not null;
create index leads_client_booking       on public.leads (client_id, booking_at) where booking_at is not null;
create index leads_client_lost          on public.leads (client_id, lost_at) where lost_at is not null;
create index leads_needs_routing        on public.leads (client_id) where branch_id is null and deleted_at is null;

-- Timeline: one kind column, one description column.
create table public.lead_activity (
  id           uuid primary key default gen_random_uuid(),
  lead_id      uuid not null references public.leads(id) on delete cascade,
  user_id      uuid references public.profiles(id),
  kind         text not null,          -- created, picked, call, status_change, remark, assigned, re_enquiry, ...
  description  text not null default '',
  meta         jsonb not null default '{}',
  created_at   timestamptz not null default now()
);
create index lead_activity_lead on public.lead_activity (lead_id, created_at desc);

create table public.lead_follow_ups (
  id          uuid primary key default gen_random_uuid(),
  lead_id     uuid not null references public.leads(id) on delete cascade,
  user_id     uuid references public.profiles(id),
  due_at      timestamptz not null,
  status      text not null default 'pending' check (status in ('pending', 'done', 'cancelled')),
  created_at  timestamptz not null default now(),
  closed_at   timestamptz
);
-- One pending follow-up per lead.
create unique index follow_ups_one_pending on public.lead_follow_ups (lead_id) where status = 'pending';
create index follow_ups_due on public.lead_follow_ups (due_at) where status = 'pending';

create table public.call_attempts (
  id            uuid primary key default gen_random_uuid(),
  lead_id       uuid not null references public.leads(id) on delete cascade,
  user_id       uuid not null references public.profiles(id),
  outcome       text not null,
  remarks       text not null,
  duration_sec  int,
  created_at    timestamptz not null default now()
);
create index call_attempts_lead on public.call_attempts (lead_id, created_at desc);
create index call_attempts_user on public.call_attempts (user_id, created_at desc);

-- Push devices (used in phase 2: notifications).
create table public.device_tokens (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles(id) on delete cascade,
  token       text not null unique,
  platform    text not null check (platform in ('android', 'ios', 'web')),
  updated_at  timestamptz not null default now()
);

-- Every intake request, accepted or rejected. Keep 30 days.
create table public.intake_logs (
  id           bigserial primary key,
  client_id    uuid,
  http_status  int not null,
  result       text not null,
  lead_id      uuid,
  error        text,
  payload      jsonb,
  created_at   timestamptz not null default now()
);
create index intake_logs_client on public.intake_logs (client_id, created_at desc);

-- updated_at
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;

create trigger clients_updated  before update on public.clients  for each row execute function public.set_updated_at();
create trigger branches_updated before update on public.branches for each row execute function public.set_updated_at();
create trigger leads_updated    before update on public.leads    for each row execute function public.set_updated_at();
