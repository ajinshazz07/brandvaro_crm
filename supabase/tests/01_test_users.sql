\set ON_ERROR_STOP 1
-- users
insert into auth.users (id, email) values
 ('aaaaaaaa-0000-0000-0000-000000000001','owner@demo.test'),
 ('aaaaaaaa-0000-0000-0000-000000000002','manager@demo.test'),
 ('aaaaaaaa-0000-0000-0000-000000000003','tele1@demo.test'),
 ('aaaaaaaa-0000-0000-0000-000000000004','tele2@demo.test'),
 ('aaaaaaaa-0000-0000-0000-000000000005','headtc@demo.test'),
 ('aaaaaaaa-0000-0000-0000-000000000006','tele3@demo.test'),
 ('aaaaaaaa-0000-0000-0000-000000000007','other@other.test');
select dev_grant_role('owner@demo.test','owner');
select dev_grant_role('manager@demo.test','manager','KOC');
select dev_grant_role('tele1@demo.test','telecaller','KOC');
select dev_grant_role('tele2@demo.test','telecaller','KOC');
select dev_grant_role('headtc@demo.test','head_telecaller','TCR');
select dev_grant_role('tele3@demo.test','telecaller','TCR');
-- other dealership
insert into clients(id,name) values ('99999999-9999-9999-9999-999999999999','Other Motors');
insert into branches(id,client_id,name,branch_code) values ('99999999-9999-9999-9999-999999999991','99999999-9999-9999-9999-999999999999','OtherBr','OTH');
insert into user_roles(user_id,role,client_id) values ('aaaaaaaa-0000-0000-0000-000000000007','owner','99999999-9999-9999-9999-999999999999');
select intake_lead('99999999-9999-9999-9999-999999999999','{"name":"Secret Customer","phone":"9000000000","branch_code":"OTH"}');

create or replace function pg_temp.as_user(u text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', u, false); end $$;
create or replace function pg_temp.check(cond boolean, msg text) returns void language plpgsql as $$
begin if not cond then raise exception 'FAIL: %', msg; end if; raise notice 'ok: %', msg; end $$;
grant execute on function pg_temp.check(boolean,text), pg_temp.as_user(text) to authenticated;
