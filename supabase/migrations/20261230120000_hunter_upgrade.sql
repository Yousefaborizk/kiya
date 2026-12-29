-- AI Business Hunter: searches that resume by themselves, contacts for each company,
-- and usage that can be seen. Adds only, except that searches which stopped
-- long ago are marked as failed so they can be retried.

alter table public.hunter_jobs
  add column customer_types text[] not null default '{}',
  add column search_plan jsonb not null default '[]',   -- [{q, country, page}]
  add column queries_done int not null default 0,
  add column known_skipped int not null default 0,      -- companies already found by an earlier search
  add column attempts int not null default 0,
  add column next_run_at timestamptz,
  add column locked_until timestamptz,
  add column state_code text,                           -- why it waits, failed or is partial; the app translates it
  add column usage jsonb not null default '{}';         -- {searches, requests, tokens}

alter table public.hunter_leads
  add column email text,
  add column phone text,
  add column whatsapp text,
  add column company_type text,
  add column site_checked_at timestamptz,
  add column scored_at timestamptz,                     -- null: not analysed yet, so score 0 means nothing
  add column domain text generated always as (
    nullif(regexp_replace(lower(btrim(coalesce(website, source_url))), '^(https?://)?(www\.)?|[/?#:].*$', '', 'g'), '')) stored;

create index idx_hunter_leads_user_domain on public.hunter_leads (user_id, domain);
create index idx_hunter_jobs_active on public.hunter_jobs (next_run_at)
  where status in ('pending','searching','scoring','drafting');

update public.hunter_leads set scored_at = updated_at where score_breakdown <> '{}'::jsonb or score > 0;
update public.hunter_jobs
   set status = 'failed', state_code = 'stopped', error_message = 'The search stopped before it finished.',
       completed_at = coalesce(completed_at, now())
 where status in ('pending','searching','scoring','drafting') and created_at < now() - interval '1 hour';

-- Only the server creates and moves searches: each one spends search and AI credit.
drop policy if exists hunter_jobs_insert_own on public.hunter_jobs;
drop policy if exists hunter_jobs_update_own on public.hunter_jobs;
drop policy if exists hunter_leads_insert_own on public.hunter_leads;
revoke insert, update on public.hunter_jobs from authenticated;
revoke insert on public.hunter_leads from authenticated;

-- ───────── The queue ─────────
-- Gives one search to one worker. The lock outlives any worker, so a crash only delays the search.
create function public.hunter_claim_job(p_job_id uuid default null) returns setof public.hunter_jobs
language sql security definer set search_path = public, pg_temp as $$
  update hunter_jobs j
     set locked_until = now() + interval '170 seconds', attempts = j.attempts + 1,
         next_run_at = null, state_code = null
   where j.id = (
     select id from hunter_jobs
      where status in ('pending','searching','scoring','drafting')
        and (p_job_id is null or id = p_job_id)
        and coalesce(next_run_at, '-infinity') <= now()
        and coalesce(locked_until, '-infinity') < now()
      order by coalesce(next_run_at, created_at)
      limit 1 for update skip locked)
  returning j.*;
$$;

-- The key the scheduler shows to the worker. Made here, so nobody has to handle it.
select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'hunter_worker_key')
 where not exists (select 1 from vault.secrets where name = 'hunter_worker_key');

create function public.hunter_worker_key_ok(p_key text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from vault.decrypted_secrets where name = 'hunter_worker_key' and decrypted_secret = p_key);
$$;

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- Every minute: end what cannot finish, and wake the worker only when a search is due.
create function public.hunter_tick() returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update hunter_jobs
     set status = case when leads_count > 0 then 'completed' else 'failed' end,
         progress = case when leads_count > 0 then 100 else progress end,
         state_code = case when leads_count > 0 then 'partial' else 'stopped' end,
         error_message = case when leads_count > 0 then error_message else coalesce(error_message, 'The search could not finish.') end,
         completed_at = now(), next_run_at = null, locked_until = null
   where status in ('pending','searching','scoring','drafting')
     and coalesce(locked_until, '-infinity') < now()
     and (attempts >= 8 or coalesce(started_at, created_at) < now() - interval '24 hours');

  if exists (select 1 from hunter_jobs
              where status in ('pending','searching','scoring','drafting')
                and coalesce(next_run_at, '-infinity') <= now()
                and coalesce(locked_until, '-infinity') < now()) then
    perform net.http_post(
      url := 'https://lqaiataygwlnyyvaoofb.supabase.co/functions/v1/hunter-extract',
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-hunter-key',
        (select decrypted_secret from vault.decrypted_secrets where name = 'hunter_worker_key')),
      body := '{}'::jsonb);
  end if;
end; $$;

-- What the searches used this month, for the whole company.
create function public.hunter_usage() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select case when is_staff() then jsonb_build_object(
    'jobs', count(*),
    'searches', coalesce(sum((usage->>'searches')::int), 0),
    'tokens', coalesce(sum((usage->>'tokens')::bigint), 0)) end
    from hunter_jobs where created_at >= date_trunc('month', now());
$$;

revoke execute on function public.hunter_claim_job(uuid), public.hunter_worker_key_ok(text),
  public.hunter_tick(), public.hunter_usage() from public, anon, authenticated;
grant execute on function public.hunter_claim_job(uuid), public.hunter_worker_key_ok(text) to service_role;
grant execute on function public.hunter_usage() to authenticated;

select cron.schedule('kiya-hunter', '* * * * *', 'select public.hunter_tick()');
-- The scheduler writes a line for every run; a week of them is enough.
select cron.schedule('kiya-cron-history', '30 3 * * *',
  $$delete from cron.job_run_details where end_time < now() - interval '7 days'$$);
