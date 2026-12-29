-- Checks for 20261230120000_hunter_upgrade.sql. Run on a LOCAL copy only, with stand-ins for pg_net and vault.
-- Everything is rolled back at the end.
begin;
create function pg_temp.ok(c boolean, m text) returns void language plpgsql as $$
begin if c is not true then raise exception 'FAILED: %', m; end if; raise notice 'ok: %', m; end $$;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000f001', 'queue@example.test');
delete from hunter_jobs; delete from net.calls;
select hunter_tick();
select pg_temp.ok((select count(*) = 0 from net.calls), 'nothing to do: the worker is not called');
insert into hunter_jobs (id, user_id, industry, status, started_at, next_run_at, locked_until, attempts, leads_count) values
 ('00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-00000000f001','waits','scoring', now(), now() + interval '5 min', null, 1, 3),
 ('00000000-0000-0000-0000-0000000000a2','00000000-0000-0000-0000-00000000f001','held','scoring', now(), null, now() + interval '1 min', 8, 3);
select hunter_tick();
select pg_temp.ok((select count(*) = 0 from net.calls), 'waiting and held searches do not call the worker');
insert into hunter_jobs (id, user_id, industry, status, started_at, locked_until, attempts, leads_count) values
 ('00000000-0000-0000-0000-0000000000b1','00000000-0000-0000-0000-00000000f001','crashed','scoring', now(), now() - interval '1 min', 1, 3),
 ('00000000-0000-0000-0000-0000000000b2','00000000-0000-0000-0000-00000000f001','old, has companies','scoring', now() - interval '25 hours', null, 1, 3),
 ('00000000-0000-0000-0000-0000000000b3','00000000-0000-0000-0000-00000000f001','old, empty','searching', now() - interval '25 hours', null, 1, 0),
 ('00000000-0000-0000-0000-0000000000b4','00000000-0000-0000-0000-00000000f001','too many tries','drafting', now(), null, 8, 3);
select hunter_tick();
select pg_temp.ok((select count(*) = 1 from net.calls where hunter_worker_key_ok(headers->>'x-hunter-key')), 'a crashed search wakes the worker, with the right key');
select pg_temp.ok((select string_agg(status || ':' || coalesce(state_code,''), ',' order by id) = 'scoring:,scoring:,scoring:,completed:partial,failed:stopped,completed:partial' from hunter_jobs), 'searches that cannot finish are closed');
select pg_temp.ok((select array_agg(industry) = '{crashed}' from hunter_claim_job()), 'the crashed search is given out');
select pg_temp.ok((select count(*) = 0 from hunter_claim_job()), 'and only once');
insert into hunter_leads (job_id, user_id, company_name, source_url, website) values ('00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-00000000f001','x','https://www.A.com/x?y','https://www.A.com:80/x?y#z');
select pg_temp.ok((select domain = 'a.com' from hunter_leads where company_name = 'x'), 'the domain is taken from the address');
rollback;
