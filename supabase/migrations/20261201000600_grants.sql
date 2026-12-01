-- =====================================================================
-- Auto Lead Pro — 6. Explicit grants (blueprint: "grant execute on each
-- function explicitly"). Default Postgres/Supabase grants are removed
-- first, then only what the app needs is given back.
-- =====================================================================

-- Tables: nobody writes directly. Reads only where RLS allows.
revoke all on all tables    in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;

grant select on public.clients, public.branches, public.profiles,
                public.user_roles, public.integration_mappings to authenticated;
grant select on public.leads_v to authenticated;

-- Functions: remove the default EXECUTE for everyone...
revoke execute on all functions in schema public from public, anon, authenticated;

-- ...then grant the helpers that views / policies call (read-only, safe)...
grant execute on function
  public.is_open(public.lead_status),
  public.ist_now(), public.ist_today(), public.ist_month_start(),
  public.mask_phone(text),
  public.me_active(), public.is_super_admin(), public.my_client_ids(),
  public.can_manage_client(uuid), public.can_manage_branch(uuid),
  public.has_branch_role(uuid, public.app_role),
  public.can_manage_lead(public.leads), public.can_see_lead(public.leads),
  public.can_see_phone(public.leads), public.can_work_lead(public.leads),
  public.lead_matches(public.leads_v, text)
to authenticated;

-- ...and the app's actions.
grant execute on function
  public.rpc_metric_counts(text[]),
  public.rpc_metric_leads(text, text, int, int),
  public.rpc_get_lead(uuid),
  public.rpc_pick_lead(uuid),
  public.rpc_start_call(uuid),
  public.rpc_log_call(uuid, text, text, timestamptz, int, text, text, public.lead_temperature),
  public.rpc_update_status(uuid, public.lead_status, text, timestamptz, text, public.lead_temperature),
  public.rpc_close_sale(uuid, text, text, text),
  public.rpc_assign_lead(uuid, uuid),
  public.rpc_route_lead(uuid, uuid),
  public.rpc_branch_telecallers(uuid),
  public.rpc_my_branches(),
  public.rpc_add_lead(uuid, text, text, text, text, text, boolean),
  public.rpc_register_device(text, text)
to authenticated;

-- Intake is called only by the edge function with the service role key.
grant execute on function public.intake_lead(uuid, jsonb, uuid) to service_role;
