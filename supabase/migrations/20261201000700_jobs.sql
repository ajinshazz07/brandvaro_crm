-- =====================================================================
-- Auto Lead Pro — 7. Scheduled jobs (pg_cron).
-- Enable first: Supabase Dashboard → Database → Extensions → pg_cron.
--
-- ONE pick rule (the blueprint had two that contradicted each other):
-- a picked New lead with no call and no follow-up after 15 minutes
-- goes back to the pool (or the shared queue).
-- =====================================================================

create extension if not exists pg_cron;

create or replace function public.job_release_stale_picks()
returns int language sql security definer set search_path = public as $$
  with released as (
    update leads set assigned_to = null, assigned_at = null, assignment_type = null
     where assignment_type = 'picked'
       and status = 'New'
       and call_attempts = 0
       and next_followup is null
       and deleted_at is null
       and assigned_at < now() - interval '15 minutes'
    returning id
  ), logged as (
    insert into lead_activity (lead_id, kind, description)
    select id, 'released', 'Returned to the pool: picked but not called within 15 minutes'
      from released
    returning 1
  )
  select count(*)::int from logged
$$;

-- Keep logs small (blueprint: retention from day one).
create or replace function public.job_cleanup_logs()
returns void language sql security definer set search_path = public as $$
  delete from intake_logs where created_at < now() - interval '30 days';
$$;

revoke execute on function public.job_release_stale_picks(), public.job_cleanup_logs()
  from public, anon, authenticated;

select cron.schedule('release-stale-picks', '*/5 * * * *', 'select public.job_release_stale_picks()');
select cron.schedule('cleanup-logs',        '15 21 * * *', 'select public.job_cleanup_logs()');
