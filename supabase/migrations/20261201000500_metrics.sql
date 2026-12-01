-- =====================================================================
-- Auto Lead Pro — 5. Metrics. Each metric is defined ONCE, here.
-- The tile count (rpc_metric_counts) and the list it opens
-- (rpc_metric_leads) both use lead_matches(), so they always agree.
-- 'my_*' metrics are the caller's own leads.
-- =====================================================================

create or replace function public.lead_matches(v public.leads_v, m text)
returns boolean language sql stable as $$
  select case
    -- Needs routing is shown even though such leads are "unverified".
    when m = 'needs_routing' then v.branch_id is null and is_open(v.status) and not v.is_test
    else
      -- Base population for every other metric
      not v.is_test and v.source_verified and v.review_reason is null
      and case m
        when 'all'                then true
        when 'open'               then is_open(v.status)
        when 'closed'             then not is_open(v.status)
        when 'new_today'          then is_open(v.status) and v.first_response_mins is null
                                       and (v.created_at at time zone 'Asia/Kolkata')::date = ist_today()
        when 'uncontacted'        then is_open(v.status) and v.first_response_mins is null
        when 'hot'                then is_open(v.status) and v.temperature = 'Hot'
        when 'hot_pending'        then is_open(v.status) and v.temperature = 'Hot' and v.first_response_mins is null
        when 'overdue'            then is_open(v.status) and v.next_followup < now()
        when 'today_followups'    then is_open(v.status)
                                       and (v.next_followup at time zone 'Asia/Kolkata')::date = ist_today()
        when 'today_missed'       then is_open(v.status) and (
                                         (v.next_followup at time zone 'Asia/Kolkata')::date <= ist_today()
                                         or (v.first_response_mins is null and v.call_attempts = 0))
        when 'unassigned'         then is_open(v.status) and v.assigned_to is null and v.branch_id is not null
        when 'queue'              then is_open(v.status) and v.queue_visible and v.assigned_to is null
        when 'pool'               then v.status = 'New' and v.assigned_to is null and v.branch_id is not null
                                       and not v.queue_visible
                                       and v.created_at > now() - interval '30 days'
        when 'sales_month'        then v.status = 'Sale Closed' and v.converted_at >= ist_month_start()
        when 'bookings_month'     then v.status = 'Booking' and v.booking_at >= ist_month_start()

        -- The caller's own leads
        when 'my_open'            then v.assigned_to = auth.uid() and is_open(v.status)
        when 'my_closed'          then v.assigned_to = auth.uid() and not is_open(v.status)
        when 'my_pending'         then v.assigned_to = auth.uid() and is_open(v.status)
                                       and v.first_response_mins is null and v.call_attempts = 0
                                       and (v.next_followup is null or v.next_followup <= now())
        when 'my_today_followups' then v.assigned_to = auth.uid() and is_open(v.status)
                                       and (v.next_followup at time zone 'Asia/Kolkata')::date = ist_today()
        when 'my_overdue'         then v.assigned_to = auth.uid() and is_open(v.status)
                                       and v.next_followup < now()
        when 'my_today_missed'    then v.assigned_to = auth.uid() and is_open(v.status) and (
                                         (v.next_followup at time zone 'Asia/Kolkata')::date <= ist_today()
                                         or (v.first_response_mins is null and v.call_attempts = 0))
        when 'my_sales_month'     then v.status = 'Sale Closed' and v.closed_by = auth.uid()
                                       and v.converted_at >= ist_month_start()
        else false
      end
  end
$$;

-- Tile counts. Exact counts, no sampling.
create or replace function public.rpc_metric_counts(p_metrics text[])
returns json language sql stable as $$
  select coalesce(json_object_agg(m, (select count(*) from leads_v v where lead_matches(v, m))), '{}'::json)
  from unnest(p_metrics) as m
$$;

-- The list behind a tile. Paginated, optional search.
create or replace function public.rpc_metric_leads(
  p_metric  text,
  p_search  text default null,
  p_limit   int  default 30,
  p_offset  int  default 0)
returns setof public.leads_v language sql stable as $$
  with s as (
    select nullif(trim(coalesce(p_search, '')), '') as q,
           nullif(regexp_replace(coalesce(p_search, ''), '\D', '', 'g'), '') as digits
  )
  select v.* from leads_v v, s
   where lead_matches(v, p_metric)
     and (s.q is null
          or v.name ilike '%' || s.q || '%'
          or v.model ilike '%' || s.q || '%'
          or (v.phone_visible and s.digits is not null and v.phone like '%' || s.digits || '%'))
   order by
     case when p_metric like '%followup%' or p_metric like '%overdue%' or p_metric like '%missed%'
          then v.next_followup end asc nulls last,
     v.created_at desc
   limit least(greatest(p_limit, 1), 100)
   offset greatest(p_offset, 0)
$$;
