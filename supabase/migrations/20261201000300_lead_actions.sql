-- =====================================================================
-- Auto Lead Pro — 3. Lead lifecycle. EVERY status / ownership change
-- goes through these functions. One action = one transaction.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Internal building blocks (not callable from the app)
-- ---------------------------------------------------------------------
create or replace function public._log(
  p_lead uuid, p_kind text, p_description text,
  p_meta jsonb default '{}', p_user uuid default auth.uid())
returns void language sql security definer set search_path = public as $$
  insert into lead_activity (lead_id, user_id, kind, description, meta)
  values (p_lead, p_user, p_kind, coalesce(p_description, ''), coalesce(p_meta, '{}'));
$$;

-- Lock the row and check the caller can at least see it.
create or replace function public._lock_lead(p_lead uuid)
returns public.leads language plpgsql security definer set search_path = public as $$
declare l leads;
begin
  select * into l from leads where id = p_lead and deleted_at is null for update;
  if not found or not can_see_lead(l) then
    raise exception 'Lead not found, or you do not have access to it';
  end if;
  return l;
end $$;

-- The allowed-transition rule, in one place.
create or replace function public._check_transition(
  p_from public.lead_status, p_to public.lead_status, p_is_manager boolean)
returns void language plpgsql immutable as $$
begin
  if p_from = p_to then return; end if;
  if p_to = 'New' then raise exception 'A lead cannot be moved back to New'; end if;
  if p_to = 'Sale Closed' then raise exception 'Use Close Sale to close a lead'; end if;
  if not is_open(p_from) and not p_is_manager then
    raise exception 'This lead has ended. Only a manager can reopen it';
  end if;
end $$;

-- Replace the pending follow-up (or clear it when p_due is null).
create or replace function public._set_followup(p_lead uuid, p_due timestamptz, p_user uuid, p_close_as text default 'cancelled')
returns void language plpgsql security definer set search_path = public as $$
begin
  update lead_follow_ups set status = p_close_as, closed_at = now()
   where lead_id = p_lead and status = 'pending';
  if p_due is not null then
    insert into lead_follow_ups (lead_id, user_id, due_at) values (p_lead, p_user, p_due);
  end if;
  update leads set next_followup = p_due where id = p_lead;
end $$;

-- Change status and stamp the event dates. The ONLY place that does it.
create or replace function public._apply_status(
  p_lead uuid, p_to public.lead_status, p_lost_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare l leads; v_ends boolean := not is_open(p_to);
begin
  select * into l from leads where id = p_lead;
  if l.status = p_to then return; end if;

  update leads set
    status          = p_to,
    -- Sale Closed stamps; leaving it clears
    converted_at    = case when p_to = 'Sale Closed' then now() end,
    closed_by       = case when p_to = 'Sale Closed' then auth.uid() end,
    closure_reason  = case when p_to = 'Sale Closed' then closure_reason end,
    final_remark    = case when p_to = 'Sale Closed' then final_remark end,
    booking_at      = case when p_to = 'Booking' then now() else booking_at end,
    -- ending without a sale stamps lost_at / lost_by
    lost_at         = case when v_ends and p_to <> 'Sale Closed' then now() end,
    lost_by         = case when v_ends and p_to <> 'Sale Closed' then auth.uid() end,
    lost_reason     = case when p_to = 'Lost' then p_lost_reason
                           when v_ends and p_to <> 'Sale Closed' then coalesce(p_lost_reason, p_to::text) end,
    -- ending clears the follow-up, queue flag and call lock
    next_followup   = case when v_ends then null else next_followup end,
    queue_visible   = case when v_ends then false else queue_visible end,
    call_lock_by    = case when v_ends then null else call_lock_by end,
    call_lock_until = case when v_ends then null else call_lock_until end,
    last_action_at  = now()
  where id = p_lead;

  if v_ends then
    update lead_follow_ups set status = 'cancelled', closed_at = now()
     where lead_id = p_lead and status = 'pending';
  end if;

  perform _log(p_lead, 'status_change', l.status || ' → ' || p_to,
               jsonb_build_object('from', l.status, 'to', p_to));
end $$;

-- ---------------------------------------------------------------------
-- App-callable actions
-- ---------------------------------------------------------------------

-- PICK a lead from the pool (telecaller) or the shared queue (head telecaller).
create or replace function public.rpc_pick_lead(p_lead uuid)
returns json language plpgsql security definer set search_path = public as $$
declare l leads; v_mode text;
begin
  l := _lock_lead(p_lead);
  if l.assigned_to = auth.uid() then return json_build_object('ok', true); end if;
  if l.assigned_to is not null then raise exception 'Someone else already took this lead'; end if;
  if l.branch_id is null then raise exception 'This lead has no branch yet'; end if;
  if not is_open(l.status) then raise exception 'This lead has ended'; end if;

  select lead_handling_mode into v_mode from branches where id = l.branch_id;
  if v_mode = 'head_telecaller' then
    if not has_branch_role(l.branch_id, 'head_telecaller') then
      raise exception 'In this branch only the head telecaller picks from the shared queue';
    end if;
    if not l.queue_visible then raise exception 'This lead is not in the shared queue'; end if;
  else
    if not has_branch_role(l.branch_id, 'telecaller') then
      raise exception 'Only telecallers of this branch can pick leads';
    end if;
    if l.status <> 'New' then raise exception 'Only New leads can be picked'; end if;
  end if;

  update leads set assigned_to = auth.uid(), assigned_at = now(),
                   assignment_type = 'picked', last_action_at = now()
   where id = p_lead;
  perform _log(p_lead, 'picked', 'Picked the lead');
  return json_build_object('ok', true);
end $$;

-- START a call: 90-second lock so two people don't call the same lead.
-- Returns the phone number to dial.
create or replace function public.rpc_start_call(p_lead uuid)
returns text language plpgsql security definer set search_path = public as $$
declare l leads;
begin
  l := _lock_lead(p_lead);
  if not can_work_lead(l) then raise exception 'Pick this lead before calling'; end if;
  if l.phone is null then raise exception 'This lead has no phone number'; end if;
  if l.call_lock_by is not null and l.call_lock_by <> auth.uid() and l.call_lock_until > now() then
    raise exception 'Another staff member is calling this lead right now';
  end if;
  update leads set call_lock_by = auth.uid(), call_lock_until = now() + interval '90 seconds'
   where id = p_lead;
  return l.phone;
end $$;

-- LOG A CALL OUTCOME. Everything in ONE transaction:
-- attempt row, counters, first response, follow-up, status, timeline.
create or replace function public.rpc_log_call(
  p_lead            uuid,
  p_outcome         text,
  p_remarks         text,
  p_next_followup   timestamptz default null,
  p_duration_sec    int default null,
  p_model           text default null,
  p_payment_type    text default null,
  p_temperature     public.lead_temperature default null)
returns json language plpgsql security definer set search_path = public as $$
declare
  l             leads;
  v_status      lead_status;
  v_follow      timestamptz;
  v_need_follow boolean := false;
  v_retry       boolean := false;
  v_lost        text;
begin
  l := _lock_lead(p_lead);
  if not can_work_lead(l) then raise exception 'You can only log calls on your own leads'; end if;
  if not is_open(l.status) then raise exception 'This lead has ended'; end if;
  if length(trim(coalesce(p_remarks, ''))) < 3 then
    raise exception 'Remarks must be at least 3 characters';
  end if;

  v_status := l.status;
  case p_outcome
    when 'Connected', 'Interested' then
      v_need_follow := true;
      if l.status = 'New' then v_status := 'Contacted'; end if;
    when 'Booking' then
      v_status := 'Booking';
    when 'Sale Closed' then
      null;                               -- the app opens the closure form next
    when 'Call Back Later' then
      v_retry := true;
      if l.status in ('New', 'Contacted') then v_status := 'Follow-up'; end if;
    when 'Not Answered', 'Busy', 'Switched Off' then
      v_retry := true;
    when 'Not Interested', 'Do Not Call' then
      v_status := 'Not Interested';
    when 'Wrong Number' then
      v_status := 'Invalid';
    when 'Duplicate Lead' then
      v_status := 'Duplicate';
    when 'Purchased Elsewhere' then
      v_status := 'Lost'; v_lost := 'Purchased Elsewhere';
    when 'Unreachable' then
      v_status := 'No Response';
    else
      raise exception 'Unknown call outcome: %', p_outcome;
  end case;

  if is_open(v_status) and p_outcome <> 'Sale Closed' then
    v_follow := coalesce(p_next_followup, case when v_retry then default_retry() end);
    if v_follow is null and v_need_follow then
      raise exception 'Please set the next follow-up';
    end if;
    v_follow := normalize_followup(v_follow);
  end if;

  insert into call_attempts (lead_id, user_id, outcome, remarks, duration_sec)
  values (p_lead, auth.uid(), p_outcome, trim(p_remarks), p_duration_sec);

  update leads set
    call_attempts       = call_attempts + 1,
    first_response_mins = coalesce(first_response_mins,
                            greatest(1, ceil(extract(epoch from now() - created_at) / 60)::int)),
    last_action_at      = now(),
    model               = coalesce(nullif(trim(p_model), ''), model),
    payment_type        = coalesce(nullif(trim(p_payment_type), ''), payment_type),
    temperature         = case when p_outcome in ('Not Interested', 'Do Not Call') then 'Cold'
                               else coalesce(p_temperature, temperature) end,
    call_lock_by        = null,
    call_lock_until     = null
  where id = p_lead;

  if p_outcome <> 'Sale Closed' then
    perform _set_followup(p_lead, v_follow, coalesce(l.assigned_to, auth.uid()), 'done');
  end if;

  perform _log(p_lead, 'call', p_outcome || ': ' || trim(p_remarks),
               jsonb_build_object('outcome', p_outcome, 'duration_sec', p_duration_sec));

  if v_status <> l.status then
    perform _apply_status(p_lead, v_status, v_lost);
  end if;

  return json_build_object('ok', true,
                           'needs_closure', p_outcome = 'Sale Closed',
                           'status', v_status,
                           'next_followup', v_follow);
end $$;

-- UPDATE STATUS by hand (the Update Lead form).
create or replace function public.rpc_update_status(
  p_lead          uuid,
  p_status        public.lead_status,
  p_remarks       text,
  p_next_followup timestamptz default null,
  p_lost_reason   text default null,
  p_temperature   public.lead_temperature default null)
returns json language plpgsql security definer set search_path = public as $$
declare l leads;
begin
  l := _lock_lead(p_lead);
  if not can_work_lead(l) then raise exception 'You cannot update this lead'; end if;
  if length(trim(coalesce(p_remarks, ''))) < 3 then
    raise exception 'Remarks must be at least 3 characters';
  end if;

  perform _check_transition(l.status, p_status, can_manage_lead(l));

  if p_status in ('Booking', 'Test Drive Scheduled', 'Test Drive Completed')
     and p_status <> l.status
     and not exists (select 1 from call_attempts
                     where lead_id = p_lead and outcome in ('Connected', 'Interested', 'Booking')) then
    raise exception 'Log a connected call before moving to %', p_status;
  end if;
  if p_status = 'Lost' and nullif(trim(coalesce(p_lost_reason, '')), '') is null then
    raise exception 'A lost reason is required';
  end if;
  if p_status = 'Follow-up' and p_next_followup is null then
    raise exception 'A follow-up date is required';
  end if;

  if is_open(p_status) and p_next_followup is not null then
    perform _set_followup(p_lead, normalize_followup(p_next_followup), coalesce(l.assigned_to, auth.uid()));
  end if;
  if p_temperature is not null then
    update leads set temperature = p_temperature where id = p_lead;
  end if;

  perform _log(p_lead, 'remark', trim(p_remarks));
  perform _apply_status(p_lead, p_status, p_lost_reason);
  update leads set last_action_at = now() where id = p_lead;
  return json_build_object('ok', true);
end $$;

-- CLOSE A SALE. The only way into 'Sale Closed'.
create or replace function public.rpc_close_sale(
  p_lead          uuid,
  p_reason        text,
  p_final_remark  text,
  p_reason_other  text default null)
returns json language plpgsql security definer set search_path = public as $$
declare l leads; v_remark text := trim(coalesce(p_final_remark, ''));
begin
  l := _lock_lead(p_lead);
  if not can_work_lead(l) then raise exception 'You cannot close this lead'; end if;
  if not is_open(l.status) then raise exception 'This lead has already ended'; end if;

  if p_reason is null or p_reason not in (
       'Vehicle Delivered', 'Booking Confirmed', 'Invoice Generated',
       'Finance Approved and Delivered', 'Exchange Delivered',
       'Direct Purchase Completed', 'Other') then
    raise exception 'Choose a closure reason';
  end if;
  if p_reason = 'Other' and nullif(trim(coalesce(p_reason_other, '')), '') is null then
    raise exception 'Describe the closure reason';
  end if;
  if length(v_remark) < 10 then
    raise exception 'The final remark must be at least 10 characters';
  end if;
  if lower(v_remark) ~ '(not interested|call ?back|duplicate|invalid|wrong number)' then
    raise exception 'The final remark contradicts a sale. Please check it';
  end if;

  perform _apply_status(p_lead, 'Sale Closed');
  update leads set
    closure_reason = case when p_reason = 'Other' then 'Other: ' || trim(p_reason_other) else p_reason end,
    final_remark   = v_remark
  where id = p_lead;
  perform _log(p_lead, 'sale_closed', v_remark, jsonb_build_object('reason', p_reason));
  return json_build_object('ok', true);
end $$;

-- ASSIGN / REASSIGN to a telecaller of the same branch.
-- Managers: any open lead in their branch.
-- Head telecaller: only a lead they claimed AND called.
create or replace function public.rpc_assign_lead(p_lead uuid, p_user uuid)
returns json language plpgsql security definer set search_path = public as $$
declare l leads; v_name text;
begin
  l := _lock_lead(p_lead);
  if l.branch_id is null then raise exception 'Route this lead to a branch first'; end if;
  if not is_open(l.status) then raise exception 'This lead has ended'; end if;

  if not can_manage_branch(l.branch_id) then
    if not has_branch_role(l.branch_id, 'head_telecaller') then
      raise exception 'You cannot assign leads';
    end if;
    if l.assigned_to is distinct from auth.uid() then
      raise exception 'Claim the lead from the shared queue first';
    end if;
    if not exists (select 1 from call_attempts where lead_id = p_lead and user_id = auth.uid()) then
      raise exception 'Call the customer and log the outcome before assigning';
    end if;
  end if;

  select p.full_name into v_name
    from user_roles r join profiles p on p.id = r.user_id
   where r.user_id = p_user and r.branch_id = l.branch_id
     and r.role = 'telecaller' and p.status = 'active';
  if not found then raise exception 'Choose an active telecaller of this branch'; end if;

  update leads set assigned_to = p_user, assigned_at = now(), assignment_type = 'assigned',
                   queue_visible = false, call_lock_by = null, call_lock_until = null,
                   last_action_at = now()
   where id = p_lead;
  update lead_follow_ups set user_id = p_user where lead_id = p_lead and status = 'pending';
  perform _log(p_lead, 'assigned', 'Assigned to ' || v_name, jsonb_build_object('to', p_user));
  return json_build_object('ok', true);
end $$;

-- ROUTE a "Needs routing" lead to a branch (managers of the client).
create or replace function public.rpc_route_lead(p_lead uuid, p_branch uuid)
returns json language plpgsql security definer set search_path = public as $$
declare l leads; b branches;
begin
  l := _lock_lead(p_lead);
  if not can_manage_client(l.client_id) then raise exception 'Only managers can route leads'; end if;
  select * into b from branches where id = p_branch and client_id = l.client_id and status = 'active';
  if not found then raise exception 'Choose an active branch of this dealership'; end if;

  update leads set branch_id = b.id, source_verified = (phone is not null),
                   review_reason = case when phone is null then 'Phone missing' end,
                   queue_visible = (b.lead_handling_mode = 'head_telecaller')
   where id = p_lead;
  perform _log(p_lead, 'routed', 'Routed to ' || b.name);
  return json_build_object('ok', true);
end $$;

-- Active telecallers of a branch (for the Assign picker).
create or replace function public.rpc_branch_telecallers(p_branch uuid)
returns table (user_id uuid, full_name text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (can_manage_branch(p_branch) or has_branch_role(p_branch, 'head_telecaller')) then
    raise exception 'You cannot see the staff of this branch';
  end if;
  return query
    select p.id, p.full_name
      from user_roles r join profiles p on p.id = r.user_id
     where r.branch_id = p_branch and r.role = 'telecaller' and p.status = 'active'
     order by p.full_name;
end $$;

-- Branches the caller can add leads to / route leads to.
create or replace function public.rpc_my_branches()
returns table (id uuid, name text, client_id uuid)
language sql stable security definer set search_path = public as $$
  select b.id, b.name, b.client_id
    from branches b
   where b.status = 'active'
     and b.client_id = any (my_client_ids())
     and (can_manage_branch(b.id)
          or exists (select 1 from user_roles r
                      where r.user_id = auth.uid() and r.branch_id = b.id
                        and r.role in ('head_telecaller', 'telecaller')))
   order by b.name
$$;

-- Lead detail: the lead (masked by the view), timeline, and what the
-- caller may do. The flags are for showing buttons; every action
-- re-checks on its own.
create or replace function public.rpc_get_lead(p_lead uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare v leads_v; l leads; v_mode text; r json;
begin
  select * into v from leads_v where id = p_lead;
  if not found then raise exception 'Lead not found, or you do not have access to it'; end if;
  select * into l from leads where id = p_lead;
  select lead_handling_mode into v_mode from branches where id = l.branch_id;

  select json_build_object(
    'lead', to_json(v),
    'timeline', coalesce((
      select json_agg(t) from (
        select a.id, a.kind, a.description, a.created_at, p.full_name as user_name
          from lead_activity a left join profiles p on p.id = a.user_id
         where a.lead_id = p_lead
         order by a.created_at desc limit 100) t), '[]'::json),
    'can', json_build_object(
      'work',   is_open(l.status) and can_work_lead(l),
      'pick',   is_open(l.status) and l.assigned_to is null and l.branch_id is not null and (
                  (v_mode = 'pool' and l.status = 'New' and has_branch_role(l.branch_id, 'telecaller'))
               or (v_mode = 'head_telecaller' and l.queue_visible and has_branch_role(l.branch_id, 'head_telecaller'))),
      'assign', is_open(l.status) and l.branch_id is not null and (
                  can_manage_branch(l.branch_id)
               or (has_branch_role(l.branch_id, 'head_telecaller') and l.assigned_to = auth.uid())),
      'route',  l.branch_id is null and can_manage_client(l.client_id),
      'reopen', not is_open(l.status) and can_manage_lead(l)
    )) into r;
  return r;
end $$;

-- Register this phone for push (used by phase 2).
create or replace function public.rpc_register_device(p_token text, p_platform text)
returns void language sql security definer set search_path = public as $$
  insert into device_tokens (user_id, token, platform) values (auth.uid(), p_token, p_platform)
  on conflict (token) do update set user_id = excluded.user_id, platform = excluded.platform, updated_at = now();
$$;
