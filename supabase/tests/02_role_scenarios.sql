\set ON_ERROR_STOP 1
\set QUIET 1
create function public.t_check(cond boolean, msg text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FAIL: %', msg; end if; raise notice 'ok: %', msg; end $$;
create function public.t_fails(sql text, expect text) returns void language plpgsql as $$
begin execute sql; raise exception 'FAIL: expected error % for %', expect, sql;
exception when others then
  if sqlerrm like 'FAIL:%' then raise; end if;
  if sqlerrm not ilike '%'||expect||'%' then raise exception 'FAIL: wrong error "%" (expected %)', sqlerrm, expect; end if;
  raise notice 'ok (blocked): %', sqlerrm; end $$;
grant execute on function public.t_check(boolean,text), public.t_fails(text,text) to authenticated;

set role authenticated;

-- ---------- TELE1 (Kochi, pool) ----------
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000003';
select t_check((select count(*) from leads_v) = 3, 'tele1 sees the 3 Kochi pool leads only');
select t_check((select bool_and(not phone_visible) from leads_v), 'tele1: phones masked before pick');
select t_check((select count(*) from leads_v where name='Secret Customer')=0, 'tele1: no cross-tenant lead');
select t_fails('select * from leads', 'permission denied');
select t_fails('update leads set status=''Lost''', 'permission denied');
select t_check((rpc_metric_counts(array['pool','my_open'])->>'pool')::int = 3, 'pool tile = 3');
select t_check((select count(*) from rpc_metric_leads('pool')) = 3, 'pool list = 3 (tile = list)');

select rpc_pick_lead((select id from leads_v where name='Arun Kumar'));
select t_check((select phone_visible and phone='+919876500001' from leads_v where name='Arun Kumar'), 'after pick tele1 sees full phone');
select t_check(rpc_start_call((select id from leads_v where name='Arun Kumar'))='+919876500001', 'start call returns phone');
select t_fails($$select rpc_log_call((select id from leads_v where name='Arun Kumar'),'Connected','okay')$$, 'follow-up');
select t_fails($$select rpc_log_call((select id from leads_v where name='Arun Kumar'),'Connected','okay', now() + interval '6 years')$$, '12 months');
select t_fails($$select rpc_log_call((select id from leads_v where name='Arun Kumar'),'Connected','okay', now() - interval '1 hour')$$, 'future');
select rpc_log_call((select id from leads_v where name='Arun Kumar'),'Connected','Customer interested in red colour', now() + interval '2 days');
select t_check((select status='Contacted' and call_attempts=1 and first_response_mins>=1 and next_followup is not null from leads_v where name='Arun Kumar'), 'Connected: New→Contacted, attempts 1, first response set, follow-up set');
select t_check(extract(hour from (select next_followup at time zone 'Asia/Kolkata' from leads_v where name='Arun Kumar')) between 9 and 19, 'follow-up inside 09–19 IST');
select t_fails($$select rpc_update_status((select id from leads_v where name='Arun Kumar'),'New','going back')$$, 'back to New');
select t_fails($$select rpc_update_status((select id from leads_v where name='Arun Kumar'),'Sale Closed','sold')$$, 'Close Sale');
select t_fails($$select rpc_close_sale((select id from leads_v where name='Arun Kumar'),'Vehicle Delivered','short')$$, '10 characters');
select t_fails($$select rpc_close_sale((select id from leads_v where name='Arun Kumar'),'Vehicle Delivered','customer said not interested later')$$, 'contradicts');
select rpc_close_sale((select id from leads_v where name='Arun Kumar'),'Vehicle Delivered','Delivered Activa red, paid in full');
select t_check((select status='Sale Closed' and converted_at is not null and closed_by=auth.uid() and next_followup is null from leads_v where name='Arun Kumar'), 'closing stamps converted_at/closed_by, clears follow-up');
select t_check((rpc_metric_counts(array['my_sales_month'])->>'my_sales_month')::int = 1, 'my_sales_month tile = 1');
select t_check((select count(*) from rpc_metric_leads('my_sales_month'))=1, 'my_sales_month list = 1');
select t_fails($$select rpc_update_status((select id from leads_v where name='Arun Kumar'),'Contacted','reopen pls')$$, 'Only a manager');

-- not-answered default retry; not-interested ends
select rpc_pick_lead((select id from leads_v where name='Meera Nair'));
select rpc_log_call((select id from leads_v where name='Meera Nair'),'Not Answered','no answer');
select t_check((select status='New' and next_followup is not null and (next_followup at time zone 'Asia/Kolkata')::time = '10:00' from leads_v where name='Meera Nair'), 'Not Answered: status kept, retry tomorrow 10:00 IST');
select t_fails($$select rpc_update_status((select id from leads_v where name='Meera Nair'),'Booking','book it')$$, 'connected call');

-- tele2 cannot touch tele1 lead
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000004';
select t_check((select count(*) from leads_v where name in ('Meera Nair','Arun Kumar'))=0, 'tele2 cannot see tele1 leads');
select t_fails($$select rpc_pick_lead((select id from leads where false))$$, 'permission denied');
select t_check((rpc_metric_counts(array['pool'])->>'pool')::int = 1, 'tele2 pool = 1 (Rahul)');

-- add lead + duplicate warning
select t_check((rpc_add_lead('22222222-2222-2222-2222-222222222221','Arun Again','98765 00001')->>'status')='duplicate_found', 'add lead warns on duplicate phone');
select t_check((rpc_add_lead('22222222-2222-2222-2222-222222222221','Arun Again','98765 00001', p_confirm_duplicate => true)->>'status')='re_enquiry', 'confirmed duplicate becomes re-enquiry');
select t_check((rpc_add_lead('22222222-2222-2222-2222-222222222221','Walk In Wilson','9123456789','Activa')->>'status')='created', 'new walk-in created');
select t_check((select assigned_to=auth.uid() and phone_visible from leads_v where name='Walk In Wilson'), 'telecaller owns the lead they added');

-- ---------- MANAGER (Kochi) ----------
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000002';
select t_check((select count(*) from leads_v where branch_id='22222222-2222-2222-2222-222222222221') = 4, 'manager sees all 4 Kochi leads');
select t_check((select count(*) from leads_v where branch_id='22222222-2222-2222-2222-222222222222') = 0, 'manager does not see Thrissur');
select t_check((select status='New' and reopen_count=1 and assigned_to is null from leads_v where name='Arun Kumar'), 're-enquiry reopened the closed lead');
select rpc_assign_lead((select id from leads_v where name='Rahul Menon'), 'aaaaaaaa-0000-0000-0000-000000000004');
select t_fails($$select rpc_assign_lead((select id from leads_v where name='Rahul Menon'), 'aaaaaaaa-0000-0000-0000-000000000006')$$, 'active telecaller of this branch');
select t_check((rpc_metric_counts(array['open','uncontacted','unassigned'])::jsonb) = (select jsonb_build_object('open',count(*) filter (where lead_matches(v,'open')),'uncontacted',count(*) filter (where lead_matches(v,'uncontacted')),'unassigned',count(*) filter (where lead_matches(v,'unassigned'))) from leads_v v), 'tiles equal lists for manager');

-- ---------- HEAD TELECALLER (Thrissur) ----------
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000005';
select t_check((rpc_metric_counts(array['queue'])->>'queue')::int = 2, 'head TC queue = 2');
select rpc_pick_lead((select id from leads_v where name='Divya Thomas'));
select t_fails($$select rpc_assign_lead((select id from leads_v where name='Divya Thomas'),'aaaaaaaa-0000-0000-0000-000000000006')$$, 'log the outcome');
select rpc_log_call((select id from leads_v where name='Divya Thomas'),'Interested','wants test ride', now() + interval '1 day');
select rpc_assign_lead((select id from leads_v where name='Divya Thomas'),'aaaaaaaa-0000-0000-0000-000000000006');
select t_check((select count(*) from leads_v where name='Divya Thomas')=0, 'after assigning, head TC no longer sees the open lead');

-- ---------- TELE3 (Thrissur, head-TC branch) ----------
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000006';
select t_check((select count(*) from leads_v)=1, 'tele3 sees only the lead assigned to them (no shared queue)');
select t_fails($$select rpc_pick_lead('00000000-0000-0000-0000-000000000000')$$, 'not found');

-- ---------- OWNER ----------
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
select t_check((rpc_metric_counts(array['needs_routing'])->>'needs_routing')::int = 1, 'owner sees 1 needs-routing lead');
select rpc_route_lead((select id from leads_v where name='No Branch Guy'),'22222222-2222-2222-2222-222222222221');
select t_check((rpc_metric_counts(array['needs_routing'])->>'needs_routing')::int = 0, 'routed lead leaves the queue');
select t_check((select count(*) from leads_v where name='Secret Customer')=0, 'owner cannot see other dealership');
select t_check((select count(*) from user_roles where client_id='99999999-9999-9999-9999-999999999999')=0, 'owner cannot see other dealership staff');

-- ---------- OTHER DEALERSHIP OWNER ----------
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000007';
select t_check((select count(*) from leads_v)=1, 'other owner sees only their 1 lead');
select t_fails($$select rpc_get_lead((select id from leads where false))$$, 'permission denied');

-- ---------- ANON ----------
reset role; set role anon;
select t_fails('select * from leads_v', 'permission denied');
select t_fails($$select rpc_metric_counts(array['all'])$$, 'permission denied');
reset role;
-- stale pick job
update leads set assigned_at = now() - interval '20 minutes' where name='Rahul Menon';
update leads set assignment_type='picked', assigned_at = now() - interval '20 minutes', call_attempts=0, next_followup=null where name='Walk In Wilson';
select t_check(job_release_stale_picks() = 1, 'job releases exactly the stale picked lead (not assigned ones)');
select t_check((select count(*) from lead_follow_ups where status='pending') = (select count(*) from leads where next_followup is not null), 'one pending follow-up row per lead with next_followup');
