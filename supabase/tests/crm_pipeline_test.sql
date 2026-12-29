-- Checks for 20261230110000_crm_pipeline.sql. Run on a LOCAL copy only:
--   psql <local db> -v ON_ERROR_STOP=1 -f supabase/tests/crm_pipeline_test.sql
-- Everything is rolled back at the end.
begin;
set local client_min_messages = notice;
create function pg_temp.ok(c boolean, m text) returns void language plpgsql as $$
begin if c is not true then raise exception 'FAILED: %', m; end if; raise notice 'ok: %', m; end $$;
create function pg_temp.fails(q text, m text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'ok: % (%)', m, sqlerrm; return; end;
  raise exception 'FAILED, was allowed: %', m;
end $$;
create function pg_temp.login(n int) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', ('00000000-0000-0000-0000-00000000a00'||n)::text, 'role','authenticated')::text, true) $$;
do $$ begin
  execute format('grant usage on schema %s to authenticated, anon', pg_my_temp_schema()::regnamespace);
  execute format('grant execute on all functions in schema %s to authenticated, anon', pg_my_temp_schema()::regnamespace);
end $$;

insert into auth.users (id, email) select ('00000000-0000-0000-0000-00000000a00'||n)::uuid, 'crmtest'||n||'@example.test' from generate_series(1,5) n;
update public.users u set role_id = r.id, full_name = r.name || ' test' from public.roles r
 where u.email = case r.name when 'super_admin' then 'crmtest1@example.test' when 'employee' then 'crmtest2@example.test'
                             when 'viewer' then 'crmtest3@example.test' when 'manager' then 'crmtest5@example.test' end; -- user 4 keeps no role
insert into public.whatsapp_conversations (id, customer_phone, customer_name, org_id)
 select '00000000-0000-0000-0000-00000000c001', '201012345678', 'Chat person', org_id from public.memberships where user_id = '00000000-0000-0000-0000-00000000a002';
insert into public.whatsapp_messages (conversation_id, content, from_me, org_id, timestamp)
 select '00000000-0000-0000-0000-00000000c001', 'm'||n, false, (select org_id from public.whatsapp_conversations where id='00000000-0000-0000-0000-00000000c001'), '2026-12-20 10:00+00'::timestamptz + n * interval '1 minute' from generate_series(1,3) n;
insert into public.hunter_jobs (id, user_id, industry) values ('00000000-0000-0000-0000-00000000d001','00000000-0000-0000-0000-00000000a002','x');
insert into public.hunter_leads (id, job_id, user_id, company_name, source_url, website) values
 ('00000000-0000-0000-0000-00000000e001','00000000-0000-0000-0000-00000000d001','00000000-0000-0000-0000-00000000a002','Lead Co','https://www.lead.co/a','https://www.lead.co/a');

set local role authenticated;

-- employee
select pg_temp.login(2);
select pg_temp.ok((select count(*) = 6 from crm_stages), 'employee reads stages');
select pg_temp.fails($q$insert into crm_stages(code,name,position,probability) values('z','z',9,1)$q$, 'employee cannot add stages');
create temp table r as select crm_convert('hunter','00000000-0000-0000-0000-00000000e001','{"name":"Lead Co","phone":"01012345678","email":"A@lead.co","website":"lead.co"}',null,'{"title":"First deal","value":1500,"currency":"USD"}') j;
select pg_temp.ok((select (j->>'created')::boolean and j->>'deal_id' is not null from r), 'lead becomes a customer with a deal');
select pg_temp.ok((select crm_convert('hunter','00000000-0000-0000-0000-00000000e001','{"name":"Again"}')->>'customer_id' = j->>'customer_id' from r), 'converting twice returns the same customer');
select pg_temp.ok((select status = 'saved' and customer_id is not null from hunter_leads), 'lead is linked');
select pg_temp.ok((select matched_on = 'phone' from crm_find_customers(p_phone => '+20 101 234 5678')), 'duplicate found by phone in another format');
select pg_temp.ok((select matched_on = 'phone' from crm_find_customers(p_phone => '201012345678@s.whatsapp.net')), 'duplicate found by WhatsApp id');
select pg_temp.ok((select matched_on = 'email' from crm_find_customers(p_email => 'a@LEAD.co')), 'duplicate found by email');
select pg_temp.ok((select matched_on = 'website' from crm_find_customers(p_website => 'http://lead.co/x')), 'duplicate found by website');
select pg_temp.ok((select count(*) = 0 from crm_find_customers('nobody','123')), 'no false duplicates');
select pg_temp.ok((select crm_convert('whatsapp','00000000-0000-0000-0000-00000000c001','{}',(j->>'customer_id')::uuid)->>'created' = 'false' from r), 'chat linked to an existing customer');
select pg_temp.fails($q$select crm_convert('whatsapp',gen_random_uuid(),'{"name":"x"}')$q$, 'unknown conversation refused');
select pg_temp.fails($q$insert into crm_events(customer_id,kind,body,created_by) select id,'deal_stage','fake','00000000-0000-0000-0000-00000000a002' from customers$q$, 'system events cannot be faked');
select pg_temp.fails($q$insert into crm_events(customer_id,kind,body,created_by) select id,'note','fake','00000000-0000-0000-0000-00000000a001' from customers$q$, 'notes cannot be signed by someone else');
insert into crm_events(customer_id,kind,body,created_by) select id,'note','real note','00000000-0000-0000-0000-00000000a002' from customers;
update crm_deals set stage_id = (select id from crm_stages where code='lost'), lost_reason = 'price', created_by = '00000000-0000-0000-0000-00000000a001';
select pg_temp.ok((select closed_at is not null and lost_reason = 'price' and created_by = '00000000-0000-0000-0000-00000000a002' from crm_deals), 'losing a deal closes it and the creator cannot be changed');
update crm_deals set stage_id = (select id from crm_stages where code='quotation');
select pg_temp.ok((select closed_at is null and lost_reason is null from crm_deals), 'reopening clears the closing data');
delete from crm_deals;
select pg_temp.ok((select count(*) = 1 from crm_deals), 'employee cannot delete deals');
select pg_temp.ok((select (crm_summary()->'pipeline'->0->>'weighted')::numeric = 750), 'weighted pipeline value');

insert into crm_tasks (title, due_at, remind_minutes, deal_id) select 'Call them', now() + interval '10 minutes', 30, id from crm_deals;
insert into crm_tasks (title, due_at, assigned_to) values ('For the manager', now() + interval '5 days', '00000000-0000-0000-0000-00000000a005');
insert into crm_tasks (title, due_at, remind_minutes) values ('Quiet', now() - interval '1 day', null);
select pg_temp.ok((select customer_id is not null and assigned_to = '00000000-0000-0000-0000-00000000a002' from crm_tasks where title='Call them'), 'task takes the customer of its deal and its creator');
select pg_temp.fails('select crm_send_reminders()', 'app users cannot run the reminder job');
reset role;
select pg_temp.ok(crm_send_reminders() = 1, 'one reminder is due');
select pg_temp.ok(crm_send_reminders() = 0, 'it is not repeated');
select pg_temp.ok((select count(*) = 1 from notifications where user_id='00000000-0000-0000-0000-00000000a005' and reference_type='crm_task'), 'assignee is told about a new task');
set local role authenticated;
update crm_tasks set due_at = due_at + interval '1 minute' where title = 'Call them';
select pg_temp.ok((select reminded_at is null from crm_tasks where title='Call them'), 'a new date re-arms the reminder');
update crm_tasks set status = 'done' where title = 'Call them';
select pg_temp.ok((select completed_at is not null and completed_by = '00000000-0000-0000-0000-00000000a002' from crm_tasks where title='Call them'), 'completing records who and when');

select pg_temp.ok((select array_agg(kind order by at desc) @> array['task_done','deal_stage','note','converted','deal_created','customer_created','whatsapp'] from r, crm_customer_timeline((j->>'customer_id')::uuid)), 'timeline shows every kind');
select pg_temp.ok((select count(*) = 1 and max((meta->>'count')::int) = 3 from r, crm_customer_timeline((j->>'customer_id')::uuid) where kind='whatsapp'), 'messages are grouped by day');
select pg_temp.ok((with p1 as (select t.* from r, crm_customer_timeline((j->>'customer_id')::uuid, null, 3) t),
  p2 as (select t.* from r, crm_customer_timeline((j->>'customer_id')::uuid, (select min(at) from p1), 100) t)
  select (select count(*) from p1) + (select count(*) from p2) = (select count(*) from r, crm_customer_timeline((j->>'customer_id')::uuid, null, 100)) from r), 'paging loses nothing');

-- viewer
select pg_temp.login(3);
select pg_temp.ok((select count(*) = 1 from crm_deals), 'viewer reads deals');
select pg_temp.fails($q$insert into crm_tasks(title,due_at) values('x',now())$q$, 'viewer cannot add tasks');
update crm_deals set value = 1;
select pg_temp.ok((select value = 1500 from crm_deals), 'viewer cannot edit deals');
select pg_temp.fails($q$select crm_convert('hunter','00000000-0000-0000-0000-00000000e001','{"name":"x"}')$q$, 'viewer cannot convert');
select pg_temp.ok((select count(*) = 0 from hunter_leads), 'other people''s leads stay private');

-- no role
select pg_temp.login(4);
select pg_temp.ok((select count(*) = 0 from crm_deals) and (select count(*) = 0 from crm_tasks) and (select count(*) = 0 from crm_events) and (select count(*) = 0 from crm_team()), 'no role sees nothing');

-- manager
select pg_temp.login(5);
select pg_temp.ok((select count(*) = 4 from crm_team()), 'team list has the four people with roles');
select pg_temp.fails($q$select crm_convert('whatsapp','00000000-0000-0000-0000-00000000c001','{"name":"x"}')$q$, 'conversations of another company refused');
delete from crm_deals;
select pg_temp.ok((select count(*) = 0 from crm_deals), 'manager can delete a deal');

reset role;
set local role anon;
select pg_temp.fails('select * from public.crm_deals', 'anonymous cannot read') ;
select pg_temp.fails('select public.crm_summary()', 'anonymous cannot call');
reset role;
rollback;
