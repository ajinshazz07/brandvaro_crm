-- =====================================================================
-- Auto Lead Pro — 4. Lead intake. ONE path for every lead:
-- the Meta/Pabbly webhook, manual "Add Lead", and (later) sheet imports.
-- A lead that cannot be routed is stored with branch_id NULL and shows
-- in the "Needs routing" queue. It is never put in an arbitrary branch.
-- =====================================================================

-- Branch resolution, deterministic and scoped to the client:
-- explicit branch id → mapping by form → mapping by page → branch code
-- → exact branch name → one unique alias/name match → NULL.
create or replace function public.resolve_branch(p_client uuid, p_data jsonb)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v uuid; v_ids uuid[]; t text;
begin
  if nullif(p_data->>'branch_id', '') is not null then
    select id into v from branches
     where id = (p_data->>'branch_id')::uuid and client_id = p_client and status = 'active';
    return v;
  end if;

  if nullif(p_data->>'form_id', '') is not null then
    select m.branch_id into v from integration_mappings m
      join branches b on b.id = m.branch_id and b.status = 'active'
     where m.client_id = p_client and m.active and m.form_id = p_data->>'form_id';
    if v is not null then return v; end if;
  end if;

  if nullif(p_data->>'page_id', '') is not null then
    select m.branch_id into v from integration_mappings m
      join branches b on b.id = m.branch_id and b.status = 'active'
     where m.client_id = p_client and m.active and m.form_id is null and m.page_id = p_data->>'page_id';
    if v is not null then return v; end if;
  end if;

  -- A branch code that matches nothing does NOT fall back: needs routing.
  if nullif(p_data->>'branch_code', '') is not null then
    select id into v from branches
     where client_id = p_client and status = 'active'
       and lower(branch_code) = lower(p_data->>'branch_code');
    return v;
  end if;

  if nullif(p_data->>'branch', '') is not null then
    select id into v from branches
     where client_id = p_client and status = 'active' and lower(name) = lower(trim(p_data->>'branch'));
    if v is not null then return v; end if;
  end if;

  t := lower(concat_ws(' ', p_data->>'branch', p_data->>'city', p_data->>'campaign',
                            p_data->>'form_name', p_data->>'ad_name'));
  if trim(t) <> '' then
    select array_agg(b.id) into v_ids from branches b
     where b.client_id = p_client and b.status = 'active'
       and exists (select 1 from unnest(b.aliases || b.name) a
                    where length(a) >= 3 and t like '%' || lower(a) || '%');
    if array_length(v_ids, 1) = 1 then return v_ids[1]; end if;   -- ambiguous → NULL
  end if;

  return null;
end $$;

-- The single intake function. Returns { status, http, lead_id, ... }.
-- status: created | re_enquiry | existing | rejected
create or replace function public.intake_lead(p_client uuid, p_data jsonb, p_actor uuid default null)
returns json language plpgsql security definer set search_path = public as $$
declare
  c         clients;
  v_name    text;
  v_phone   text;
  v_meta    text;
  v_branch  uuid;
  v_mode    text;
  v_old     leads;
  v_reopen  boolean;
  v_id      uuid;
  v_remarks text := nullif(trim(coalesce(p_data->>'remarks', '')), '');
begin
  select * into c from clients where id = p_client;
  if not found then
    return json_build_object('status', 'rejected', 'http', 404, 'error', 'Unknown client');
  end if;
  if c.status <> 'active' then
    return json_build_object('status', 'rejected', 'http', 403, 'error', 'Client is not active');
  end if;

  v_name  := nullif(trim(coalesce(p_data->>'name', '')), '');
  v_phone := normalize_phone(p_data->>'phone', c.default_country_code);
  v_meta  := nullif(trim(coalesce(p_data->>'meta_lead_id', '')), '');

  if v_name is null and v_phone is null then
    return json_build_object('status', 'rejected', 'http', 400, 'error', 'A name or phone is required');
  end if;
  if coalesce((p_data->>'is_test')::boolean, false)
     or lower(coalesce(v_name, '')) in ('test', 'test lead', 'dummy') then
    return json_build_object('status', 'rejected', 'http', 200, 'error', 'Test submission ignored');
  end if;

  -- 1. Same Meta lead id for this client → return it unchanged (idempotent).
  if v_meta is not null then
    select id into v_id from leads where client_id = c.id and meta_lead_id = v_meta;
    if found then
      return json_build_object('status', 'existing', 'http', 200, 'lead_id', v_id);
    end if;
  end if;

  v_branch := resolve_branch(c.id, p_data);
  select lead_handling_mode into v_mode from branches where id = v_branch;

  -- 2. Same phone for this client → re-enquiry on the existing lead.
  if v_phone is not null then
    select * into v_old from leads
     where client_id = c.id and phone = v_phone and deleted_at is null and not is_test
     order by created_at desc limit 1
     for update;
    if found then
      v_reopen := not is_open(v_old.status)
               or v_old.temperature = 'Cold'
               or v_old.created_at < now() - interval '7 days';

      update leads set duplicate_count = duplicate_count + 1, last_reenquiry_at = now()
       where id = v_old.id;

      if v_reopen then
        update lead_follow_ups set status = 'cancelled', closed_at = now()
         where lead_id = v_old.id and status = 'pending';
        update leads set
          status = 'New', temperature = null,
          assigned_to = null, assigned_at = null, assignment_type = null,
          next_followup = null, call_lock_by = null, call_lock_until = null,
          converted_at = null, closed_by = null, closure_reason = null, final_remark = null,
          lost_at = null, lost_by = null, lost_reason = null,
          reopen_count = reopen_count + 1,
          -- move branch only if the lead had none
          branch_id = coalesce(branch_id, v_branch),
          queue_visible = coalesce((select lead_handling_mode = 'head_telecaller'
                                      from branches where id = coalesce(v_old.branch_id, v_branch)), false)
        where id = v_old.id;
      end if;

      perform _log(v_old.id, 're_enquiry',
                   'New enquiry from ' || coalesce(p_data->>'source', 'unknown source')
                     || case when v_reopen then ' — lead reopened' else '' end
                     || coalesce(' — ' || v_remarks, ''),
                   jsonb_build_object('source', p_data->>'source', 'campaign', p_data->>'campaign',
                                      'reopened', v_reopen),
                   p_actor);
      return json_build_object('status', 're_enquiry', 'http', 200,
                               'lead_id', v_old.id, 'reopened', v_reopen);
    end if;
  end if;

  -- 3. New lead.
  insert into leads (
    client_id, branch_id, name, phone, email, model, source, campaign,
    meta_lead_id, page_id, form_id, ad_id, raw_payload,
    queue_visible, source_verified, review_reason)
  values (
    c.id, v_branch, coalesce(v_name, 'Unknown'), v_phone,
    nullif(trim(coalesce(p_data->>'email', '')), ''),
    nullif(trim(coalesce(p_data->>'model', '')), ''),
    coalesce(nullif(trim(coalesce(p_data->>'source', '')), ''), 'Manual'),
    nullif(trim(coalesce(p_data->>'campaign', '')), ''),
    v_meta, p_data->>'page_id', p_data->>'form_id', p_data->>'ad_id',
    p_data->'raw',
    coalesce(v_mode = 'head_telecaller', false),
    v_branch is not null and v_phone is not null,
    case when v_branch is null then 'No branch matched'
         when v_phone is null then 'Phone missing' end)
  returning id into v_id;

  perform _log(v_id, 'created',
               'Lead created from ' || coalesce(nullif(p_data->>'source', ''), 'Manual')
                 || case when v_branch is null then ' — needs routing' else '' end,
               '{}', p_actor);
  if v_remarks is not null then
    perform _log(v_id, 'remark', v_remarks, '{}', p_actor);
  end if;

  return json_build_object('status', 'created', 'http', 201,
                           'lead_id', v_id, 'branch_id', v_branch,
                           'needs_routing', v_branch is null);
end $$;

-- ADD LEAD from the app. Warns about a duplicate phone first:
-- call once with p_confirm_duplicate = false; if it returns
-- 'duplicate_found', ask the user, then call again with true.
create or replace function public.rpc_add_lead(
  p_branch             uuid,
  p_name               text,
  p_phone              text,
  p_model              text default null,
  p_source             text default 'Walk-in',
  p_remarks            text default null,
  p_confirm_duplicate  boolean default false)
returns json language plpgsql security definer set search_path = public as $$
declare b branches; v_phone text; v_existing uuid; r json;
begin
  select * into b from branches where id = p_branch and status = 'active';
  if not found then raise exception 'Choose a branch'; end if;
  if not (can_manage_branch(b.id)
          or has_branch_role(b.id, 'telecaller')
          or has_branch_role(b.id, 'head_telecaller')) then
    raise exception 'You cannot add leads to this branch';
  end if;
  if nullif(trim(coalesce(p_name, '')), '') is null then raise exception 'Name is required'; end if;

  v_phone := normalize_phone(p_phone, (select default_country_code from clients where id = b.client_id));
  if v_phone is null then raise exception 'Phone number is required'; end if;
  if length(v_phone) < 11 then raise exception 'Phone number looks too short'; end if;

  if not p_confirm_duplicate then
    select id into v_existing from leads
     where client_id = b.client_id and phone = v_phone and deleted_at is null and not is_test
     order by created_at desc limit 1;
    if found then
      return json_build_object('status', 'duplicate_found', 'lead_id', v_existing,
                               'visible', exists (select 1 from leads_v where id = v_existing));
    end if;
  end if;

  r := intake_lead(b.client_id,
         jsonb_build_object('branch_id', b.id, 'name', p_name, 'phone', v_phone,
                            'model', p_model, 'source', p_source, 'remarks', p_remarks),
         auth.uid());

  -- A telecaller who adds a new lead owns it.
  if r->>'status' = 'created' and has_branch_role(b.id, 'telecaller') then
    update leads set assigned_to = auth.uid(), assigned_at = now(), assignment_type = 'self_added',
                     queue_visible = false
     where id = (r->>'lead_id')::uuid;
  end if;
  -- Tell the app whether it may open the lead afterwards.
  return (r::jsonb || jsonb_build_object('visible',
            exists (select 1 from leads_v where id = (r->>'lead_id')::uuid)))::json;
end $$;
