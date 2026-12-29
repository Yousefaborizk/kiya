-- Backs the completed app screens: file storage, audit log, dashboard figures,
-- staff accounts created by an admin, and editing an expense.
-- Adds only; no business row is changed or deleted.

-- ───────────────────────── File storage ─────────────────────────
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('product-images', 'product-images', true, 5242880, array['image/jpeg','image/png','image/webp','image/gif']),
  ('avatars', 'avatars', true, 2097152, array['image/jpeg','image/png','image/webp']),
  ('employee-documents', 'employee-documents', false, 20971520, array['application/pdf','image/jpeg','image/png','image/webp',
    'application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'])
on conflict (id) do nothing;

create policy kiya_product_images_select on storage.objects for select to authenticated
  using (bucket_id = 'product-images' and (select public.is_staff()));
create policy kiya_product_images_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'product-images' and (select public.has_role('admin','manager','employee')));
create policy kiya_product_images_delete on storage.objects for delete to authenticated
  using (bucket_id = 'product-images' and (select public.has_role('admin','manager','employee')));

-- Each user keeps their picture in a folder named after their own id.
create policy kiya_avatars_select on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy kiya_avatars_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy kiya_avatars_delete on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- A document file is readable by whoever can read its row in employee_documents.
create policy kiya_employee_docs_select on storage.objects for select to authenticated
  using (bucket_id = 'employee-documents' and ((select public.is_admin())
    or exists (select 1 from public.employee_documents d where d.file_url = objects.name)));
create policy kiya_employee_docs_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'employee-documents' and (select public.is_admin()));
create policy kiya_employee_docs_delete on storage.objects for delete to authenticated
  using (bucket_id = 'employee-documents' and (select public.is_admin()));

-- ───────────────────────── Audit log ─────────────────────────
-- Keeps who changed what. Updates store only the columns that changed.
create or replace function public.write_audit_log() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_old jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_new jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_id uuid := (coalesce(v_new, v_old)->>'id')::uuid;
  v_user uuid;
begin
  if tg_op = 'UPDATE' then
    select jsonb_object_agg(o.key, o.value), jsonb_object_agg(o.key, v_new->o.key) into v_old, v_new
      from jsonb_each(v_old) o
     where o.value is distinct from v_new->o.key and o.key not in ('updated_at','last_login_at');
    if v_new is null then return null; end if;
  end if;
  select id into v_user from users where id = auth.uid();
  insert into audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  values (v_user, lower(tg_op), tg_table_name, v_id, v_old, v_new);
  return null;
end; $$;
revoke all on function public.write_audit_log() from public, anon, authenticated;

do $$ declare t text; begin
  foreach t in array array['users','roles','settings','branches','departments','job_titles','employees',
    'employee_salaries','employee_documents','customers','products','product_categories','warehouses',
    'invoices','payments','expenses','accounts','journal_entries'] loop
    execute format('drop trigger if exists trg_audit_%1$s on public.%1$I', t);
    execute format('create trigger trg_audit_%1$s after insert or update or delete on public.%1$I for each row execute function public.write_audit_log()', t);
  end loop;
end $$;

-- Only the trigger writes to the log, so nobody can add made-up entries.
drop policy if exists audit_logs_insert on public.audit_logs;
create index if not exists idx_audit_logs_created_at on public.audit_logs (created_at desc);
create index if not exists idx_audit_logs_table_created on public.audit_logs (table_name, created_at desc);
create index if not exists idx_audit_logs_user_id on public.audit_logs (user_id);

-- ───────────────────────── Dashboard ─────────────────────────
-- Runs with the caller's own rights, so each role sees only what it may read.
create or replace function public.get_dashboard_overview(p_months int default 6) returns jsonb
language plpgsql stable set search_path to 'public', 'pg_temp' as $$
declare
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_month date := date_trunc('month', v_today)::date;
  v_from date := (date_trunc('month', v_today) - make_interval(months => least(greatest(coalesce(p_months, 6), 1), 24) - 1))::date;
  v_prev date := (date_trunc('month', v_today) - interval '1 month')::date;
  -- Same day of the previous month, so a part month is compared with a part month.
  v_prev_to date := (v_today - interval '1 month')::date;
  v_finance boolean := has_role('admin','manager','accountant');
  v_result jsonb;
begin
  if not is_staff() then
    raise exception 'ليس لديك صلاحية لتنفيذ هذه العملية' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'finance', v_finance,
    'sales_month', coalesce(sum(total) filter (where counted and invoice_date between v_month and v_today), 0),
    'sales_previous', coalesce(sum(total) filter (where counted and invoice_date between v_prev and v_prev_to), 0),
    'invoices_month', count(*) filter (where counted and invoice_date between v_month and v_today),
    'receivables', coalesce(sum(total - coalesce(paid_amount, 0)) filter (where is_open), 0),
    'open_invoices', count(*) filter (where is_open),
    'overdue', coalesce(sum(total - coalesce(paid_amount, 0)) filter (where is_open and due_date < v_today), 0),
    'overdue_invoices', count(*) filter (where is_open and due_date < v_today)
  ) into v_result
  from (select *, status in ('issued','paid','partially_paid') counted, status in ('issued','partially_paid') is_open from invoices) i;

  v_result := v_result || jsonb_build_object(
    'collected_month', (select coalesce(sum(amount), 0) from payments where payment_date between v_month and v_today),
    'customers', (select count(*) from customers where is_active),
    'products', (select count(*) from products where is_active),
    'employees', (select count(*) from employees where status = 'active'),
    'low_stock', (select count(*) from products p where p.is_active and p.min_stock_level > 0
      and coalesce((select sum(s.quantity) from inventory_stock s where s.product_id = p.id), 0) < p.min_stock_level),
    'monthly', (
      select jsonb_agg(jsonb_build_object('month', to_char(m, 'YYYY-MM'), 'sales', coalesce(s.sales, 0),
        'revenue', case when v_finance then coalesce(j.revenue, 0) end,
        'expenses', case when v_finance then coalesce(j.expenses, 0) end) order by m)
      from generate_series(v_from::timestamp, v_month::timestamp, interval '1 month') m
      left join (select date_trunc('month', invoice_date) k, sum(total) sales from invoices
        where status in ('issued','paid','partially_paid') and invoice_date between v_from and v_today group by 1) s on s.k = m
      left join (select date_trunc('month', e.entry_date) k,
          sum(l.credit - l.debit) filter (where a.account_type = 'revenue') revenue,
          sum(l.debit - l.credit) filter (where a.account_type = 'expense') expenses
        from journal_entries e join journal_entry_lines l on l.entry_id = e.id join accounts a on a.id = l.account_id
        where e.status = 'posted' and e.entry_date between v_from and v_today group by 1) j on j.k = m),
    'top_products', coalesce((select jsonb_agg(x) from (
      select p.id, p.name, p.name_en, p.name_zh, sum(it.total) total, sum(it.quantity) quantity
      from invoice_items it join invoices i on i.id = it.invoice_id join products p on p.id = it.product_id
      where i.status in ('issued','paid','partially_paid') and i.invoice_date between v_from and v_today
      group by p.id order by 5 desc, p.id limit 5) x), '[]'),
    'top_customers', coalesce((select jsonb_agg(x) from (
      select c.id, c.name, sum(i.total) total, count(*) invoices from invoices i join customers c on c.id = i.customer_id
      where i.status in ('issued','paid','partially_paid') and i.invoice_date between v_from and v_today
      group by c.id order by 3 desc, c.id limit 5) x), '[]'),
    'recent_invoices', coalesce((select jsonb_agg(x) from (
      select i.id, i.invoice_number, i.invoice_date, i.total, i.status, c.name customer_name
      from invoices i left join customers c on c.id = i.customer_id order by i.created_at desc limit 5) x), '[]'));
  return v_result;
end; $$;

-- ───────────────────────── Expenses ─────────────────────────
-- Editing voids the old accounting entry and posts a new one in its place.
create or replace function public.update_expense_with_journal(p_expense_id uuid, p_expense jsonb) returns uuid
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_entry uuid; v_target uuid; v_acc uuid := nullif(p_expense->>'account_id','')::uuid;
  v_amount numeric := round((p_expense->>'amount')::numeric, 2);
  v_method text := coalesce(nullif(p_expense->>'payment_method',''),'cash');
  v_desc text := nullif(trim(p_expense->>'description'),'');
  v_date date := coalesce(nullif(p_expense->>'expense_date','')::date, current_date);
begin
  perform assert_role('admin','accountant');
  perform 1 from expenses where id = p_expense_id for update;
  if not found then raise exception 'المصروف غير موجود'; end if;
  if v_desc is null then raise exception 'وصف المصروف مطلوب'; end if;
  if v_amount is null or v_amount <= 0 then raise exception 'قيمة المصروف يجب أن تكون أكبر من صفر'; end if;
  if v_acc is null or not exists (select 1 from accounts where id = v_acc and is_active and account_type = 'expense') then
    raise exception 'الحساب المختار ليس حساب مصروفات نشط';
  end if;
  v_target := case when v_method='cash' then get_account_id('1110') else coalesce(get_account_id('1120'), get_account_id('1110')) end;
  if v_target is null then raise exception 'حساب الخزينة/البنك غير موجود أو موقوف'; end if;
  update journal_entries set status = 'voided'
   where reference_type = 'expense' and reference_id = p_expense_id and status = 'posted';
  update expenses set expense_date = v_date, description = v_desc, amount = v_amount, account_id = v_acc,
    payment_method = v_method, reference = nullif(p_expense->>'reference',''), notes = nullif(p_expense->>'notes',''),
    branch_id = nullif(p_expense->>'branch_id','')::uuid
   where id = p_expense_id;
  insert into journal_entries (entry_number, entry_date, description, reference_type, reference_id, status, posted_at, posted_by, created_by)
  values (gen_journal_number('JE-EXP'), v_date, 'مصروف: ' || v_desc, 'expense', p_expense_id, 'posted', now(), auth.uid(), auth.uid())
  returning id into v_entry;
  insert into journal_entry_lines (entry_id, account_id, debit, credit, description, line_order) values
    (v_entry, v_acc, v_amount, 0, v_desc, 0), (v_entry, v_target, 0, v_amount, 'دفع مصروف', 1);
  return p_expense_id;
end; $$;

create index if not exists idx_expenses_expense_date on public.expenses (expense_date desc);

-- ───────────────────────── Staff accounts ─────────────────────────
-- An account made by an admin joins the admin's company instead of getting a new
-- one. app_metadata can only be set with the service key, never at sign-up.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_org uuid := nullif(new.raw_app_meta_data->>'organization_id','')::uuid;
begin
  if v_org is not null then
    if coalesce((new.raw_app_meta_data->>'inbox_access')::boolean, false) then
      insert into public.memberships (org_id, user_id, role) values (v_org, new.id, 'member');
    end if;
  else
    insert into public.organizations (name, owner_id)
    values (coalesce(new.raw_user_meta_data->>'company_name', new.email, 'New organization'), new.id)
    returning id into v_org;
    insert into public.memberships (org_id, user_id, role) values (v_org, new.id, 'owner');
  end if;
  insert into public.users (id, email, full_name, organization_id)
  values (new.id, new.email,
          coalesce(nullif(new.raw_user_meta_data->>'full_name',''), split_part(new.email,'@',1), 'User'), v_org)
  on conflict do nothing;
  return new;
end; $$;

revoke all on function public.get_dashboard_overview(int), public.update_expense_with_journal(uuid, jsonb), public.handle_new_user() from public, anon;
revoke all on function public.handle_new_user() from authenticated;
grant execute on function public.get_dashboard_overview(int), public.update_expense_with_journal(uuid, jsonb) to authenticated, service_role;
