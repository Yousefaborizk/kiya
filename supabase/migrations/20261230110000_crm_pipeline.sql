-- kiya CRM: sales pipeline, tasks with reminders, customer history, and turning
-- leads and conversations into customers. Adds only; no existing data is changed.

-- ───────── Tables ─────────
create table public.crm_stages (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  name_en text,
  name_zh text,
  position int not null,
  probability int not null check (probability between 0 and 100),
  kind text not null default 'open' check (kind in ('open','won','lost')),
  is_active boolean not null default true
);

create table public.crm_deals (
  id uuid primary key default gen_random_uuid(),
  title text not null check (btrim(title) <> ''),
  customer_id uuid references public.customers(id) on delete set null,
  stage_id uuid not null references public.crm_stages(id) on delete restrict,
  value numeric(14,2) not null default 0 check (value >= 0),
  currency text not null default 'EGP',
  expected_close_date date,
  owner_id uuid references public.users(id) on delete set null,
  source text not null default 'manual' check (source in ('manual','hunter','whatsapp','facebook')),
  notes text,
  lost_reason text,
  invoice_id uuid references public.invoices(id) on delete set null,
  stage_changed_at timestamptz not null default now(),
  closed_at timestamptz,
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.crm_tasks (
  id uuid primary key default gen_random_uuid(),
  title text not null check (btrim(title) <> ''),
  notes text,
  type text not null default 'follow_up' check (type in ('follow_up','call','meeting','message','email','quote','other')),
  priority text not null default 'normal' check (priority in ('low','normal','high')),
  status text not null default 'open' check (status in ('open','done','cancelled')),
  due_at timestamptz not null,
  remind_minutes int default 30 check (remind_minutes >= 0), -- null: no reminder
  reminded_at timestamptz,
  assigned_to uuid references public.users(id) on delete set null,
  customer_id uuid references public.customers(id) on delete cascade,
  deal_id uuid references public.crm_deals(id) on delete cascade,
  completed_at timestamptz,
  completed_by uuid references public.users(id) on delete set null,
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- What happened with a customer or a deal. People add the first four kinds;
-- the rest are written by triggers.
create table public.crm_events (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid references public.customers(id) on delete cascade,
  deal_id uuid references public.crm_deals(id) on delete cascade,
  kind text not null check (kind in ('note','call','meeting','email','deal_created','deal_stage','task_done','converted')),
  body text,
  metadata jsonb not null default '{}'::jsonb,
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default clock_timestamp(),
  check (customer_id is not null or deal_id is not null),
  check (kind not in ('note','call','meeting','email') or btrim(coalesce(body,'')) <> '')
);

alter table public.customers add column source text;
alter table public.hunter_leads add column customer_id uuid references public.customers(id) on delete set null;
alter table public.whatsapp_conversations add column customer_id uuid references public.customers(id) on delete set null;
alter table public.facebook_conversations add column customer_id uuid references public.customers(id) on delete set null;

create index idx_crm_deals_stage on public.crm_deals (stage_id);
create index idx_crm_deals_customer on public.crm_deals (customer_id);
create index idx_crm_deals_owner on public.crm_deals (owner_id);
create index idx_crm_deals_created_by on public.crm_deals (created_by);
create index idx_crm_deals_invoice on public.crm_deals (invoice_id);
create index idx_crm_tasks_assignee on public.crm_tasks (assigned_to, status, due_at);
create index idx_crm_tasks_due on public.crm_tasks (status, due_at);
create index idx_crm_tasks_customer on public.crm_tasks (customer_id);
create index idx_crm_tasks_deal on public.crm_tasks (deal_id);
create index idx_crm_tasks_created_by on public.crm_tasks (created_by);
create index idx_crm_tasks_completed_by on public.crm_tasks (completed_by);
create index idx_crm_tasks_reminder on public.crm_tasks (due_at)
  where status = 'open' and reminded_at is null and remind_minutes is not null;
create index idx_crm_events_customer on public.crm_events (customer_id, created_at desc);
create index idx_crm_events_deal on public.crm_events (deal_id, created_at desc);
create index idx_crm_events_created_by on public.crm_events (created_by);
create index idx_hunter_leads_customer on public.hunter_leads (customer_id);
create index idx_whatsapp_conversations_customer on public.whatsapp_conversations (customer_id);
create index idx_facebook_conversations_customer on public.facebook_conversations (customer_id);

insert into public.crm_stages (code, name, name_en, name_zh, position, probability, kind) values
  ('new',         'جديدة',       'New',         '新商机', 1, 10,  'open'),
  ('contacted',   'تم التواصل',  'Contacted',   '已联系', 2, 25,  'open'),
  ('quotation',   'عرض سعر',     'Quotation',   '报价',   3, 50,  'open'),
  ('negotiation', 'تفاوض',       'Negotiation', '谈判',   4, 75,  'open'),
  ('won',         'تم البيع',    'Won',         '成交',   5, 100, 'won'),
  ('lost',        'لم تكتمل',    'Lost',        '丢单',   6, 0,   'lost');

-- ───────── Who can do what: same roles as customers ─────────
alter table public.crm_stages enable row level security;
alter table public.crm_deals enable row level security;
alter table public.crm_tasks enable row level security;
alter table public.crm_events enable row level security;

revoke all on public.crm_stages, public.crm_deals, public.crm_tasks, public.crm_events from anon, authenticated;
grant select, insert, update, delete on public.crm_stages, public.crm_deals, public.crm_tasks to authenticated;
grant select, insert, delete on public.crm_events to authenticated;
grant all on public.crm_stages, public.crm_deals, public.crm_tasks, public.crm_events to service_role;

create policy crm_stages_select on public.crm_stages for select to authenticated using ((select is_staff()));
create policy crm_stages_insert on public.crm_stages for insert to authenticated with check ((select is_admin()));
create policy crm_stages_update on public.crm_stages for update to authenticated using ((select is_admin())) with check ((select is_admin()));
create policy crm_stages_delete on public.crm_stages for delete to authenticated using ((select is_admin()));

create policy crm_deals_select on public.crm_deals for select to authenticated using ((select is_staff()));
create policy crm_deals_insert on public.crm_deals for insert to authenticated with check ((select has_role('admin','manager','accountant','employee')));
create policy crm_deals_update on public.crm_deals for update to authenticated using ((select has_role('admin','manager','accountant','employee'))) with check ((select has_role('admin','manager','accountant','employee')));
create policy crm_deals_delete on public.crm_deals for delete to authenticated using ((select has_role('admin','manager')));

create policy crm_tasks_select on public.crm_tasks for select to authenticated using ((select is_staff()));
create policy crm_tasks_insert on public.crm_tasks for insert to authenticated with check ((select has_role('admin','manager','accountant','employee')));
create policy crm_tasks_update on public.crm_tasks for update to authenticated using ((select has_role('admin','manager','accountant','employee'))) with check ((select has_role('admin','manager','accountant','employee')));
create policy crm_tasks_delete on public.crm_tasks for delete to authenticated using ((select has_role('admin','manager')) or (created_by = (select auth.uid()) and (select has_role('accountant','employee'))));

create policy crm_events_select on public.crm_events for select to authenticated using ((select is_staff()));
create policy crm_events_insert on public.crm_events for insert to authenticated with check (
  (select has_role('admin','manager','accountant','employee')) and created_by = (select auth.uid())
  and kind in ('note','call','meeting','email'));
create policy crm_events_delete on public.crm_events for delete to authenticated using (
  kind in ('note','call','meeting','email')
  and ((select is_admin()) or (created_by = (select auth.uid()) and (select has_role('manager','accountant','employee')))));

-- ───────── Deals ─────────
create function public.crm_deal_before() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_kind text;
begin
  if tg_op = 'INSERT' then
    new.created_by := coalesce(auth.uid(), new.created_by);
    new.owner_id := coalesce(new.owner_id, auth.uid());
    new.created_at := now();
    new.stage_changed_at := now();
  else
    new.created_by := case when new.created_by is null then null else old.created_by end;
    new.created_at := old.created_at;
    new.stage_changed_at := case when new.stage_id is distinct from old.stage_id then now() else old.stage_changed_at end;
  end if;
  select kind into v_kind from crm_stages where id = new.stage_id;
  if v_kind = 'open' then
    new.closed_at := null;
  elsif tg_op = 'INSERT' or new.stage_id is distinct from old.stage_id then
    new.closed_at := now();
  else
    new.closed_at := old.closed_at;
  end if;
  if v_kind is distinct from 'lost' then new.lost_reason := null; end if;
  if new.invoice_id is not null and (tg_op = 'INSERT' or new.invoice_id is distinct from old.invoice_id)
     and not exists (select 1 from invoices i where i.id = new.invoice_id and i.customer_id = new.customer_id) then
    raise exception 'الفاتورة لا تخص عميل هذه الصفقة' using errcode = '23514';
  end if;
  new.updated_at := now();
  return new;
end; $$;
create trigger trg_crm_deal_before before insert or update on public.crm_deals
  for each row execute function public.crm_deal_before();

create function public.crm_deal_after() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    insert into crm_events (customer_id, deal_id, kind, body, metadata, created_by)
    values (new.customer_id, new.id, 'deal_created', new.title,
            jsonb_build_object('value', new.value, 'currency', new.currency), auth.uid());
  else
    if new.stage_id is distinct from old.stage_id then
      insert into crm_events (customer_id, deal_id, kind, body, metadata, created_by)
      values (new.customer_id, new.id, 'deal_stage', new.title,
              jsonb_build_object('from', old.stage_id, 'to', new.stage_id, 'reason', new.lost_reason), auth.uid());
    end if;
    -- The history and the tasks of a deal follow it to its new customer.
    if new.customer_id is distinct from old.customer_id and new.customer_id is not null then
      update crm_events set customer_id = new.customer_id where deal_id = new.id;
      update crm_tasks set customer_id = new.customer_id where deal_id = new.id;
    end if;
  end if;
  if new.owner_id is not null and new.owner_id is distinct from auth.uid()
     and (tg_op = 'INSERT' or new.owner_id is distinct from old.owner_id) then
    insert into notifications (user_id, type, title, body, icon, reference_type, reference_id)
    values (new.owner_id, 'crm', 'صفقة جديدة مسندة إليك', new.title, 'lead', 'crm_deal', new.id);
  end if;
  return null;
end; $$;
create trigger trg_crm_deal_after after insert or update on public.crm_deals
  for each row execute function public.crm_deal_after();

-- ───────── Tasks ─────────
create function public.crm_task_before() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    new.created_by := coalesce(auth.uid(), new.created_by);
    new.assigned_to := coalesce(new.assigned_to, auth.uid());
    new.created_at := now();
    new.reminded_at := null;
  else
    new.created_by := case when new.created_by is null then null else old.created_by end;
    new.created_at := old.created_at;
    -- A new date, reminder or assignee deserves a new reminder.
    if (new.due_at, new.remind_minutes, new.assigned_to) is distinct from (old.due_at, old.remind_minutes, old.assigned_to) then
      new.reminded_at := null;
    end if;
  end if;
  if new.deal_id is not null then
    select coalesce(d.customer_id, new.customer_id) into new.customer_id from crm_deals d where d.id = new.deal_id;
  end if;
  if new.status = 'done' then
    if tg_op = 'INSERT' or old.status <> 'done' then
      new.completed_at := now();
      new.completed_by := auth.uid();
    else
      new.completed_at := old.completed_at;
      new.completed_by := case when new.completed_by is null then null else old.completed_by end;
    end if;
  else
    new.completed_at := null;
    new.completed_by := null;
  end if;
  new.updated_at := now();
  return new;
end; $$;
create trigger trg_crm_task_before before insert or update on public.crm_tasks
  for each row execute function public.crm_task_before();

create function public.crm_task_after() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.status = 'done' and (tg_op = 'INSERT' or old.status <> 'done')
     and (new.customer_id is not null or new.deal_id is not null) then
    insert into crm_events (customer_id, deal_id, kind, body, metadata, created_by)
    values (new.customer_id, new.deal_id, 'task_done', new.title, jsonb_build_object('type', new.type), auth.uid());
  end if;
  if new.status = 'open' and new.assigned_to is not null and new.assigned_to is distinct from auth.uid()
     and (tg_op = 'INSERT' or new.assigned_to is distinct from old.assigned_to) then
    insert into notifications (user_id, type, title, body, icon, reference_type, reference_id)
    values (new.assigned_to, 'crm', 'مهمة جديدة مسندة إليك', new.title, 'task', 'crm_task', new.id);
  end if;
  return null;
end; $$;
create trigger trg_crm_task_after after insert or update on public.crm_tasks
  for each row execute function public.crm_task_after();

create trigger trg_activity_crm_deals after insert or delete or update on public.crm_deals
  for each row execute function public.log_activity();
create trigger trg_activity_crm_tasks after insert or delete or update on public.crm_tasks
  for each row execute function public.log_activity();

-- Called by the scheduler. Each task is reminded once per due date.
create function public.crm_send_reminders() returns int
language plpgsql security definer set search_path = public, pg_temp as $$
declare n int;
begin
  with due as (
    update crm_tasks t set reminded_at = now()
     where t.status = 'open' and t.reminded_at is null and t.remind_minutes is not null
       and t.due_at - make_interval(mins => t.remind_minutes) <= now()
       and exists (select 1 from users u where u.id = t.assigned_to and coalesce(u.is_active, true))
    returning t.id, t.title, t.assigned_to, t.customer_id, t.due_at
  )
  insert into notifications (user_id, type, title, body, icon, reference_type, reference_id)
  select d.assigned_to, 'crm',
         case when d.due_at < now() then 'مهمة فات موعدها' else 'تذكير بمهمة' end,
         d.title || coalesce(' - ' || c.name, ''), 'task', 'crm_task', d.id
    from due d left join customers c on c.id = d.customer_id;
  get diagnostics n = row_count;
  return n;
end; $$;

-- ───────── Leads and conversations become customers ─────────
create function public.crm_phone_key(p text) returns text
language sql immutable set search_path = public, pg_temp as $$
  -- The last 10 digits, so 01012345678 and +201012345678 are the same number.
  select case when length(d) >= 8 then right(d, 10) end
    from (select regexp_replace(split_part(coalesce(p,''), '@', 1), '\D', '', 'g') as d) x;
$$;

create function public.crm_site_key(p text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select nullif(regexp_replace(lower(btrim(coalesce(p,''))), '^(https?://)?(www\.)?|[/?#].*$', '', 'g'), '');
$$;

-- Customers that may already be this person or company.
create function public.crm_find_customers(p_name text default null, p_phone text default null,
  p_email text default null, p_website text default null)
returns table (id uuid, name text, customer_code text, phone text, matched_on text)
language sql stable set search_path = public, pg_temp as $$
  select c.id, c.name, c.customer_code, c.phone, m.matched_on
    from customers c
    cross join lateral (select case
      when crm_phone_key(p_phone) is not null and (
           crm_phone_key(p_phone) in (crm_phone_key(c.phone), crm_phone_key(c.contact_person_phone))
        or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(c.phones) = 'array' then c.phones else '[]' end) x
                    where crm_phone_key(x->>'number') = crm_phone_key(p_phone))) then 'phone'
      when btrim(coalesce(p_email,'')) <> '' and (
           lower(btrim(p_email)) in (lower(c.email), lower(c.contact_person_email))
        or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(c.emails) = 'array' then c.emails else '[]' end) x
                    where lower(x->>'email') = lower(btrim(p_email)))) then 'email'
      when crm_site_key(p_website) = crm_site_key(c.website) then 'website'
      when btrim(coalesce(p_name,'')) <> '' and lower(btrim(p_name)) in (lower(btrim(c.name)), lower(btrim(c.legal_name))) then 'name'
    end as matched_on) m
   where m.matched_on is not null and coalesce(c.is_active, true)
   order by array_position(array['phone','email','website','name'], m.matched_on), c.created_at
   limit 10;
$$;

-- Runs with the caller's rights: a lead or conversation the caller cannot see is "not found",
-- and only roles that may add customers can create one. Calling it twice returns the same customer.
create function public.crm_convert(p_source text, p_source_id uuid, p_customer jsonb default '{}'::jsonb,
  p_customer_id uuid default null, p_deal jsonb default null) returns jsonb
language plpgsql set search_path = public, pg_temp as $$
declare
  v_customer uuid; v_deal uuid; v_created boolean := false;
  v_phone text := nullif(btrim(p_customer->>'phone'), '');
  v_email text := nullif(btrim(p_customer->>'email'), '');
begin
  perform assert_role('admin','manager','accountant','employee');
  if p_source = 'hunter' then
    select customer_id into v_customer from hunter_leads where id = p_source_id for update;
  elsif p_source = 'whatsapp' then
    select customer_id into v_customer from whatsapp_conversations where id = p_source_id for update;
  elsif p_source = 'facebook' then
    select customer_id into v_customer from facebook_conversations where id = p_source_id for update;
  else
    raise exception 'مصدر غير معروف: %', p_source using errcode = '22023';
  end if;
  if not found then
    raise exception 'العميل المحتمل أو المحادثة غير موجودة' using errcode = 'P0002';
  end if;

  if v_customer is null then
    if p_customer_id is not null then
      select id into v_customer from customers where id = p_customer_id;
      if v_customer is null then
        raise exception 'العميل غير موجود' using errcode = 'P0002';
      end if;
    else
      if btrim(coalesce(p_customer->>'name','')) = '' then
        raise exception 'اسم العميل مطلوب' using errcode = '23502';
      end if;
      insert into customers (name, phone, email, website, country, notes, customer_type, source, created_by, phones, emails)
      values (btrim(p_customer->>'name'), v_phone, v_email,
              nullif(btrim(p_customer->>'website'), ''), nullif(btrim(p_customer->>'country'), ''),
              nullif(btrim(p_customer->>'notes'), ''),
              coalesce(nullif(p_customer->>'customer_type',''), case when p_source = 'hunter' then 'company' else 'individual' end),
              p_source, auth.uid(),
              case when v_phone is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object('number', v_phone, 'label', 'mobile', 'is_primary', true)) end,
              case when v_email is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object('email', v_email, 'label', 'info', 'is_primary', true)) end)
      returning id into v_customer;
      v_created := true;
    end if;
    if p_source = 'hunter' then
      update hunter_leads set customer_id = v_customer, status = case when status in ('new','ignored') then 'saved' else status end where id = p_source_id;
    elsif p_source = 'whatsapp' then
      update whatsapp_conversations set customer_id = v_customer where id = p_source_id;
    else
      update facebook_conversations set customer_id = v_customer where id = p_source_id;
    end if;
    if p_deal is not null then
      insert into crm_deals (title, customer_id, stage_id, value, currency, source)
      values (coalesce(nullif(btrim(p_deal->>'title'), ''), (select name from customers where id = v_customer)), v_customer,
              (select id from crm_stages where kind = 'open' and is_active order by position limit 1),
              coalesce((p_deal->>'value')::numeric, 0), coalesce(nullif(p_deal->>'currency',''), 'EGP'), p_source)
      returning id into v_deal;
    end if;
  end if;
  return jsonb_build_object('customer_id', v_customer, 'deal_id', v_deal, 'created', v_created);
end; $$;

create function public.crm_log_conversion() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.customer_id is not null and new.customer_id is distinct from old.customer_id then
    insert into crm_events (customer_id, kind, body, metadata, created_by)
    values (new.customer_id, 'converted',
            case when tg_table_name = 'hunter_leads' then to_jsonb(new)->>'company_name' else to_jsonb(new)->>'customer_name' end,
            jsonb_build_object('source', tg_argv[0], 'id', new.id), auth.uid());
  end if;
  return null;
end; $$;
create trigger trg_crm_converted after update of customer_id on public.hunter_leads
  for each row execute function public.crm_log_conversion('hunter');
create trigger trg_crm_converted after update of customer_id on public.whatsapp_conversations
  for each row execute function public.crm_log_conversion('whatsapp');
create trigger trg_crm_converted after update of customer_id on public.facebook_conversations
  for each row execute function public.crm_log_conversion('facebook');

-- ───────── Reading ─────────
-- Names for the "assigned to" lists; the users table itself stays closed to non-admins.
create function public.crm_team() returns table (id uuid, full_name text, can_edit boolean, can_manage boolean)
language sql stable security definer set search_path = public, pg_temp as $$
  select u.id, u.full_name, r.name <> 'viewer', r.name in ('super_admin','admin','manager') from users u join roles r on r.id = u.role_id
   where public.is_staff() and coalesce(u.is_active, true) order by u.full_name;
$$;

-- Everything that happened with a customer, newest first. Page with the last row's time.
create function public.crm_customer_timeline(p_customer_id uuid, p_before timestamptz default null, p_limit int default 30)
returns table (at timestamptz, kind text, body text, ref_type text, ref_id uuid, actor uuid, meta jsonb)
language sql stable set search_path = public, pg_temp as $$
  select * from (
    select e.created_at, e.kind, e.body,
           case when e.deal_id is not null then 'crm_deal' end, e.deal_id, e.created_by,
           e.metadata || jsonb_build_object('event_id', e.id)
      from crm_events e where e.customer_id = p_customer_id
    union all
    select c.created_at, 'customer_created', c.name, null, null, c.created_by, '{}'::jsonb
      from customers c where c.id = p_customer_id
    union all
    select i.created_at, 'invoice', i.invoice_number, 'invoice', i.id, i.created_by,
           jsonb_build_object('total', i.total, 'status', i.status)
      from invoices i where i.customer_id = p_customer_id
    union all
    select p.created_at, 'payment', i.invoice_number, 'invoice', i.id, p.created_by,
           jsonb_build_object('amount', p.amount, 'method', p.payment_method)
      from payments p join invoices i on i.id = p.invoice_id where i.customer_id = p_customer_id
    union all
    -- One line per conversation per day, not one per message.
    select max(m.timestamp), 'whatsapp', (array_agg(m.content order by m.timestamp desc))[1],
           'whatsapp_conversation', c.id, null, jsonb_build_object('count', count(*))
      from whatsapp_conversations c join whatsapp_messages m on m.conversation_id = c.id
     where c.customer_id = p_customer_id group by c.id, (m.timestamp at time zone 'Africa/Cairo')::date
    union all
    select max(m.timestamp), 'facebook', (array_agg(m.content order by m.timestamp desc))[1],
           'facebook_conversation', c.id, null, jsonb_build_object('count', count(*))
      from facebook_conversations c join facebook_messages m on m.conversation_id = c.id
     where c.customer_id = p_customer_id group by c.id, (m.timestamp at time zone 'Africa/Cairo')::date
  ) t (at, kind, body, ref_type, ref_id, actor, meta)
  where t.at is not null and (p_before is null or t.at < p_before)
  order by t.at desc limit least(greatest(p_limit, 1), 100);
$$;

create function public.crm_customer_summary(p_customer_id uuid) returns jsonb
language sql stable set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'invoiced', coalesce((select sum(total) from invoices where customer_id = p_customer_id and status not in ('draft','cancelled')), 0),
    'paid', coalesce((select sum(paid_amount) from invoices where customer_id = p_customer_id and status not in ('draft','cancelled')), 0),
    'open_deals', (select count(*) from crm_deals where customer_id = p_customer_id and closed_at is null),
    'open_tasks', (select count(*) from crm_tasks where customer_id = p_customer_id and status = 'open'));
$$;

-- For the dashboard: the whole pipeline, and the caller's own tasks.
create function public.crm_summary(p_tz text default 'Africa/Cairo') returns jsonb
language sql stable set search_path = public, pg_temp as $$
  with d as (
    select d.currency, d.value, s.probability from crm_deals d join crm_stages s on s.id = d.stage_id where s.kind = 'open'
  ), t as (
    select due_at from crm_tasks where status = 'open' and assigned_to = auth.uid()
  )
  select jsonb_build_object(
    'open_deals', (select count(*) from d),
    'pipeline', coalesce((select jsonb_agg(x) from (select currency, sum(value) as value, round(sum(value * probability / 100), 2) as weighted
                                                      from d group by currency order by 2 desc) x), '[]'::jsonb),
    'overdue_tasks', (select count(*) from t where due_at < now()),
    'today_tasks', (select count(*) from t where due_at >= now() and (due_at at time zone p_tz)::date = (now() at time zone p_tz)::date));
$$;

-- ───────── Who may call what ─────────
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname, p.prorettype = 'trigger'::regtype as is_trg
             from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'crm\_%'
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig);
    if not f.is_trg and f.proname <> 'crm_send_reminders' then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;

-- ───────── Live updates and the reminder schedule ─────────
alter publication supabase_realtime add table public.crm_deals, public.crm_tasks;

create extension if not exists pg_cron;
select cron.schedule('kiya-crm-reminders', '*/5 * * * *', 'select public.crm_send_reminders()');
