-- kiya: database hardening and business-logic fixes
-- Part 1: roles helpers, functions, triggers, constraints.

-- ───────── Role helpers ─────────
create or replace function public.get_current_user_role() returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select r.name from public.users u join public.roles r on r.id = u.role_id
  where u.id = auth.uid() and coalesce(u.is_active, true) limit 1;
$$;

create or replace function public.has_role(variadic p_roles text[]) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(public.get_current_user_role() = 'super_admin'
               or public.get_current_user_role() = any(p_roles), false);
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(public.get_current_user_role() in ('super_admin','admin'), false);
$$;

create or replace function public.is_super_admin() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(public.get_current_user_role() = 'super_admin', false);
$$;

-- Any active account that has been given a role.
create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select public.get_current_user_role() is not null;
$$;

create or replace function public.assert_role(variadic p_roles text[]) returns void
language plpgsql stable set search_path = public, pg_temp as $$
begin
  if not public.has_role(variadic p_roles) then
    raise exception 'ليس لديك صلاحية لتنفيذ هذه العملية' using errcode = '42501';
  end if;
end; $$;

-- ───────── Users cannot raise their own privileges ─────────
create or replace function public.guard_user_privileges() returns trigger
language plpgsql set search_path = public, pg_temp as $$
declare
  v_elevated uuid[];
begin
  -- Direct API calls only; owner-rights functions and the service key are trusted.
  if current_user not in ('authenticated','anon') then
    return coalesce(new, old);
  end if;
  if public.is_super_admin() then
    return coalesce(new, old);
  end if;
  select array_agg(id) into v_elevated from public.roles where name in ('super_admin','admin');
  if tg_op in ('UPDATE','DELETE') and old.id <> auth.uid() and old.role_id = any(v_elevated) then
    raise exception 'لا يمكن تعديل حساب مدير إلا بواسطة المدير العام' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  if tg_op = 'INSERT' then
    if new.role_id = any(v_elevated) then
      raise exception 'منح هذا الدور للمدير العام فقط' using errcode = '42501';
    end if;
    return new;
  end if;
  if (new.role_id, new.role, new.organization_id, new.is_active, new.id, new.email)
     is distinct from (old.role_id, old.role, old.organization_id, old.is_active, old.id, old.email) then
    if not public.is_admin() or old.id = auth.uid() then
      raise exception 'لا يمكنك تغيير الدور أو حالة حسابك' using errcode = '42501';
    end if;
    if new.role_id is distinct from old.role_id and new.role_id = any(v_elevated) then
      raise exception 'منح هذا الدور للمدير العام فقط' using errcode = '42501';
    end if;
  end if;
  return new;
end; $$;
drop trigger if exists trg_users_guard on public.users;
create trigger trg_users_guard before insert or update or delete on public.users
  for each row execute function public.guard_user_privileges();

-- New sign-ups get a profile row, without any role until an admin gives one.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare new_org_id uuid;
begin
  insert into public.organizations (name, owner_id)
  values (coalesce(new.raw_user_meta_data->>'company_name', new.email, 'New organization'), new.id)
  returning id into new_org_id;
  insert into public.memberships (org_id, user_id, role) values (new_org_id, new.id, 'owner');
  insert into public.users (id, email, full_name, organization_id)
  values (new.id, new.email,
          coalesce(nullif(new.raw_user_meta_data->>'full_name',''), split_part(new.email,'@',1), 'User'), new_org_id)
  on conflict do nothing;
  return new;
end; $$;

create or replace function public.log_activity() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare _user_id uuid := auth.uid(); _entity_id uuid;
begin
  if _user_id is null or not exists (select 1 from public.users where id = _user_id) then
    return coalesce(new, old);
  end if;
  if tg_op = 'DELETE' then _entity_id := old.id; else _entity_id := new.id; end if;
  insert into public.employee_activities (user_id, action, module, entity_type, entity_id, metadata)
  values (_user_id, lower(tg_op), tg_table_name, tg_table_name, _entity_id,
          jsonb_build_object('operation', tg_op, 'table', tg_table_name));
  return coalesce(new, old);
end; $$;

-- ───────── Codes: one generator per table, no duplicate numbers ─────────
drop trigger if exists trg_customer_code on public.customers;
drop trigger if exists trg_product_code on public.products;

create or replace function public.generate_customer_code() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if coalesce(new.customer_code,'') = '' then
    perform pg_advisory_xact_lock(hashtext('kiya.customer_code'));
    new.customer_code := 'CUS-' || lpad((select coalesce(max(substring(customer_code from 5)::int),0)+1
      from public.customers where customer_code ~ '^CUS-[0-9]{1,9}$')::text, 6, '0');
  end if;
  return new;
end; $$;

create or replace function public.generate_product_code() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if coalesce(new.product_code,'') = '' then
    perform pg_advisory_xact_lock(hashtext('kiya.product_code'));
    new.product_code := 'PRD-' || lpad((select coalesce(max(substring(product_code from 5)::int),0)+1
      from public.products where product_code ~ '^PRD-[0-9]{1,9}$')::text, 6, '0');
  end if;
  return new;
end; $$;

-- ───────── Stock: exactly one trigger moves the balance ─────────
drop trigger if exists trigger_update_stock on public.inventory_transactions;
drop function if exists public.update_inventory_stock();

-- A stock count may legitimately be zero.
alter table public.inventory_transactions drop constraint if exists inventory_transactions_quantity_check;
alter table public.inventory_transactions add constraint inventory_transactions_quantity_check
  check (quantity > 0 or (transaction_type = 'adjustment' and quantity >= 0));
alter table public.inventory_stock drop constraint if exists inventory_stock_pw_unique;
alter table public.hunter_leads drop constraint if exists hunter_leads_job_source_unique;

-- ───────── Invoices ─────────
-- Writes the items, takes the stock and returns the subtotal computed here, not by the client.
create or replace function public.apply_invoice_items(p_invoice_id uuid, p_items jsonb) returns numeric
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_item jsonb; v_pid uuid; v_wid uuid; v_qty numeric; v_price numeric; v_disc numeric;
  v_line numeric; v_sum numeric := 0; v_stock numeric;
begin
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'الفاتورة يجب أن تحتوي على صنف واحد على الأقل';
  end if;
  -- Lock in a fixed order so that two invoices saved together cannot block each other.
  perform 1 from inventory_stock s
   where exists (select 1 from jsonb_array_elements(p_items) e
                 where e->>'product_id' = s.product_id::text and e->>'warehouse_id' = s.warehouse_id::text)
   order by s.id for update;

  for v_item in select * from jsonb_array_elements(p_items) loop
    v_pid := nullif(v_item->>'product_id','')::uuid;
    v_wid := nullif(v_item->>'warehouse_id','')::uuid;
    v_qty := round((v_item->>'quantity')::numeric, 3);
    v_price := round((v_item->>'unit_price')::numeric, 2);
    v_disc := round(coalesce((v_item->>'discount')::numeric, 0), 2);
    if v_pid is null or v_wid is null then raise exception 'اختر المنتج والمخزن لكل صنف'; end if;
    if v_qty is null or v_qty <= 0 then raise exception 'كمية الصنف يجب أن تكون أكبر من صفر'; end if;
    if v_price is null or v_price < 0 then raise exception 'سعر الصنف غير صحيح'; end if;
    v_line := round(v_qty * v_price, 2) - v_disc;
    if v_disc < 0 or v_line < 0 then raise exception 'خصم الصنف غير صحيح'; end if;

    select quantity into v_stock from inventory_stock where product_id = v_pid and warehouse_id = v_wid;
    v_stock := coalesce(v_stock, 0);
    if v_stock < v_qty then
      raise exception 'الكمية غير كافية للمنتج "%" في مستودع "%". المتاح: %, المطلوب: %',
        coalesce((select name from products where id = v_pid),''),
        coalesce((select name from warehouses where id = v_wid),''), v_stock, v_qty;
    end if;

    insert into invoice_items (invoice_id, product_id, warehouse_id, quantity, unit_price, discount, total, description)
    values (p_invoice_id, v_pid, v_wid, v_qty, v_price, v_disc, v_line, nullif(btrim(v_item->>'description'),''));
    update inventory_stock set quantity = quantity - v_qty, last_updated_at = now()
     where product_id = v_pid and warehouse_id = v_wid;
    insert into inventory_transactions (product_id, warehouse_id, transaction_type, quantity, unit_price,
      reference_type, reference_id, created_by)
    values (v_pid, v_wid, 'out', v_qty, v_price, 'invoice', p_invoice_id, auth.uid());
    v_sum := v_sum + v_line;
  end loop;
  return v_sum;
end; $$;

create or replace function public.set_invoice_totals(p_invoice_id uuid, p_subtotal numeric, p_invoice jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_disc numeric := round(coalesce((p_invoice->>'discount')::numeric, 0), 2);
  v_tax numeric := round(coalesce((p_invoice->>'tax')::numeric, 0), 2);
begin
  if v_disc < 0 or v_disc > p_subtotal then raise exception 'خصم الفاتورة غير صحيح'; end if;
  if v_tax < 0 then raise exception 'ضريبة الفاتورة غير صحيحة'; end if;
  update invoices set subtotal = p_subtotal, discount = v_disc, tax = v_tax,
    total = p_subtotal - v_disc + v_tax, updated_at = now() where id = p_invoice_id;
end; $$;

create or replace function public.create_invoice_with_items(p_invoice jsonb, p_items jsonb) returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id uuid; v_paid numeric;
begin
  perform assert_role('admin','manager','accountant','employee');
  if coalesce(p_invoice->>'status','issued') not in ('issued','paid','partially_paid') then
    raise exception 'حالة الفاتورة غير مدعومة عند الإنشاء';
  end if;
  insert into invoices (invoice_number, customer_id, invoice_date, due_date, status, payment_method, notes, branch_id, created_by)
  values (coalesce(p_invoice->>'invoice_number',''), nullif(p_invoice->>'customer_id','')::uuid,
    coalesce(nullif(p_invoice->>'invoice_date','')::date, current_date), nullif(p_invoice->>'due_date','')::date,
    'issued', nullif(p_invoice->>'payment_method',''), nullif(p_invoice->>'notes',''),
    nullif(p_invoice->>'branch_id','')::uuid, auth.uid())
  returning id into v_id;
  perform set_invoice_totals(v_id, apply_invoice_items(v_id, p_items), p_invoice);
  perform create_invoice_journal(v_id);
  -- Money received with the invoice becomes a real payment with its own entry.
  v_paid := round(coalesce((p_invoice->>'paid_amount')::numeric, 0), 2);
  if v_paid > 0 then
    perform create_payment_atomic(v_id, v_paid, nullif(p_invoice->>'payment_method',''), null, null);
  end if;
  return v_id;
end; $$;

create or replace function public.restore_invoice_stock(p_invoice_id uuid) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into inventory_transactions (product_id, warehouse_id, transaction_type, quantity, unit_price,
    reference_type, reference_id, created_by)
  select product_id, warehouse_id, 'in', quantity, unit_price, 'invoice_cancel', p_invoice_id, auth.uid()
  from invoice_items where invoice_id = p_invoice_id and product_id is not null and warehouse_id is not null;
$$;

create or replace function public.update_invoice_with_items(p_invoice_id uuid, p_invoice jsonb, p_items jsonb) returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_inv invoices%rowtype;
begin
  perform assert_role('admin','manager','accountant','employee');
  select * into v_inv from invoices where id = p_invoice_id for update;
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  if v_inv.status = 'cancelled' then raise exception 'لا يمكن تعديل فاتورة ملغية'; end if;
  if v_inv.paid_amount > 0 then
    raise exception 'لا يمكن تعديل فاتورة مدفوعة (المدفوع: %). استرد الدفعات أولاً.', v_inv.paid_amount;
  end if;
  perform restore_invoice_stock(p_invoice_id);
  delete from invoice_items where invoice_id = p_invoice_id;
  perform void_invoice_journal(p_invoice_id);
  update invoices set
    customer_id = coalesce(nullif(p_invoice->>'customer_id','')::uuid, customer_id),
    invoice_date = coalesce(nullif(p_invoice->>'invoice_date','')::date, invoice_date),
    due_date = nullif(p_invoice->>'due_date','')::date,
    payment_method = nullif(p_invoice->>'payment_method',''),
    notes = nullif(p_invoice->>'notes','')
  where id = p_invoice_id;
  perform set_invoice_totals(p_invoice_id, apply_invoice_items(p_invoice_id, p_items), p_invoice);
  perform create_invoice_journal(p_invoice_id);
  return p_invoice_id;
end; $$;

create or replace function public.cancel_invoice_with_stock(p_invoice_id uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_inv invoices%rowtype;
begin
  perform assert_role('admin','manager','accountant');
  select * into v_inv from invoices where id = p_invoice_id for update;
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  if v_inv.status = 'cancelled' then raise exception 'الفاتورة ملغية بالفعل'; end if;
  if v_inv.paid_amount > 0 then
    raise exception 'لا يمكن إلغاء فاتورة مدفوعة (المدفوع: %). استرد الدفعات أولاً.', v_inv.paid_amount;
  end if;
  perform restore_invoice_stock(p_invoice_id);
  update invoices set status = 'cancelled', updated_at = now() where id = p_invoice_id;
  perform void_invoice_journal(p_invoice_id);
end; $$;

create or replace function public.create_payment_atomic(p_invoice_id uuid, p_amount numeric,
  p_payment_method text default null, p_reference text default null, p_notes text default null) returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_payment_id uuid; v_inv invoices%rowtype; v_amount numeric := round(p_amount, 2); v_paid numeric;
begin
  perform assert_role('admin','manager','accountant','employee');
  if v_amount is null or v_amount <= 0 then raise exception 'قيمة الدفعة يجب أن تكون أكبر من صفر'; end if;
  select * into v_inv from invoices where id = p_invoice_id for update;
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  if v_inv.status in ('cancelled','draft') then
    raise exception 'لا يمكن تسجيل دفعة على فاتورة ملغية أو مسودة';
  end if;
  v_paid := coalesce(v_inv.paid_amount, 0);
  if v_amount > v_inv.total - v_paid then
    raise exception 'قيمة الدفعة (%) أكبر من المتبقي على الفاتورة (%)', v_amount, v_inv.total - v_paid;
  end if;
  insert into payments (invoice_id, amount, payment_date, payment_method, reference, notes, created_by)
  values (p_invoice_id, v_amount, current_date, coalesce(nullif(p_payment_method,''),'cash'), p_reference, p_notes, auth.uid())
  returning id into v_payment_id;
  update invoices set paid_amount = v_paid + v_amount,
    status = case when v_paid + v_amount >= total then 'paid' else 'partially_paid' end, updated_at = now()
  where id = p_invoice_id;
  perform create_payment_journal(v_payment_id);
  return v_payment_id;
end; $$;

-- A voided entry no longer blocks the new one that replaces it.
create or replace function public.create_invoice_journal(p_invoice_id uuid) returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_inv invoices%rowtype; v_cogs numeric; v_entry uuid; v_vat numeric;
  v_ar uuid := get_account_id('1130'); v_rev uuid := get_account_id('4100'); v_vat_id uuid := get_account_id('2120');
  v_cogs_id uuid := get_account_id('5100'); v_stock_id uuid := get_account_id('1140');
begin
  select * into v_inv from invoices where id = p_invoice_id;
  if not found then raise exception 'الفاتورة غير موجودة: %', p_invoice_id; end if;
  if v_inv.status in ('cancelled','draft') then return null; end if;
  if exists (select 1 from journal_entries where reference_type='invoice' and reference_id=p_invoice_id and status <> 'voided') then
    return null;
  end if;
  if v_ar is null or v_rev is null then
    raise exception 'حساب المدينون (1130) أو إيرادات المبيعات (4100) غير موجود أو موقوف';
  end if;
  v_vat := coalesce(v_inv.tax, 0);
  if v_vat > 0 and v_vat_id is null then
    raise exception 'حساب ضريبة القيمة المضافة (2120) غير موجود أو موقوف';
  end if;
  select round(coalesce(sum(ii.quantity * coalesce(p.purchase_price,0)),0),2) into v_cogs
  from invoice_items ii left join products p on p.id = ii.product_id where ii.invoice_id = p_invoice_id;

  insert into journal_entries (entry_number, entry_date, description, reference_type, reference_id, status, posted_at, posted_by, created_by)
  values (gen_journal_number('JE-INV'), v_inv.invoice_date, 'فاتورة مبيعات رقم ' || v_inv.invoice_number,
    'invoice', p_invoice_id, 'posted', now(), auth.uid(), auth.uid()) returning id into v_entry;
  insert into journal_entry_lines (entry_id, account_id, debit, credit, description, line_order) values
    (v_entry, v_ar, v_inv.total, 0, 'مدينون - ' || v_inv.invoice_number, 0),
    (v_entry, v_rev, 0, v_inv.subtotal - v_inv.discount, 'إيراد مبيعات - ' || v_inv.invoice_number, 1);
  if v_vat > 0 then
    insert into journal_entry_lines (entry_id, account_id, debit, credit, description, line_order)
    values (v_entry, v_vat_id, 0, v_vat, 'ضريبة قيمة مضافة - ' || v_inv.invoice_number, 2);
  end if;
  if v_cogs > 0 and v_cogs_id is not null and v_stock_id is not null then
    insert into journal_entry_lines (entry_id, account_id, debit, credit, description, line_order) values
      (v_entry, v_cogs_id, v_cogs, 0, 'تكلفة بضاعة مباعة - ' || v_inv.invoice_number, 3),
      (v_entry, v_stock_id, 0, v_cogs, 'صرف مخزون - ' || v_inv.invoice_number, 4);
  end if;
  return v_entry;
end; $$;

create or replace function public.create_payment_journal(p_payment_id uuid) returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_pay payments%rowtype; v_num text; v_entry uuid; v_target uuid;
  v_ar uuid := get_account_id('1130'); v_cash uuid := get_account_id('1110'); v_bank uuid := get_account_id('1120');
begin
  select * into v_pay from payments where id = p_payment_id;
  if not found then raise exception 'الدفعة غير موجودة'; end if;
  if exists (select 1 from journal_entries where reference_type='payment' and reference_id=p_payment_id and status <> 'voided') then
    return null;
  end if;
  v_target := case when coalesce(v_pay.payment_method,'cash') = 'cash' then v_cash else coalesce(v_bank, v_cash) end;
  if v_ar is null or v_target is null then raise exception 'حساب المدينون أو الخزينة/البنك غير موجود أو موقوف'; end if;
  select invoice_number into v_num from invoices where id = v_pay.invoice_id;
  insert into journal_entries (entry_number, entry_date, description, reference_type, reference_id, status, posted_at, posted_by, created_by)
  values (gen_journal_number('JE-PAY'), coalesce(v_pay.payment_date, current_date), 'دفعة على فاتورة ' || coalesce(v_num,''),
    'payment', p_payment_id, 'posted', now(), auth.uid(), auth.uid()) returning id into v_entry;
  insert into journal_entry_lines (entry_id, account_id, debit, credit, description, line_order) values
    (v_entry, v_target, v_pay.amount, 0, 'تحصيل دفعة', 0),
    (v_entry, v_ar, 0, v_pay.amount, 'تخفيض مدينون', 1);
  return v_entry;
end; $$;

-- ───────── Manual journal and expenses ─────────
create or replace function public.create_journal_entry(p_header jsonb, p_lines jsonb) returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id uuid; v_line jsonb; v_d numeric; v_c numeric; v_td numeric := 0; v_tc numeric := 0; v_order int := 0;
  v_status text := coalesce(nullif(p_header->>'status',''),'draft');
begin
  perform assert_role('admin','accountant');
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) < 2 then
    raise exception 'القيد يجب أن يحتوي على بندين على الأقل';
  end if;
  if v_status not in ('draft','posted') then raise exception 'حالة القيد غير صحيحة'; end if;
  -- reference_* belongs to automatic entries only, so it is never taken from the client.
  insert into journal_entries (entry_number, entry_date, description, status, posted_at, posted_by, notes, branch_id, created_by)
  values (coalesce(nullif(p_header->>'entry_number',''), gen_journal_number('JE')),
    coalesce(nullif(p_header->>'entry_date','')::date, current_date), p_header->>'description', v_status,
    case when v_status='posted' then now() end, case when v_status='posted' then auth.uid() end,
    nullif(p_header->>'notes',''), nullif(p_header->>'branch_id','')::uuid, auth.uid()) returning id into v_id;
  for v_line in select * from jsonb_array_elements(p_lines) loop
    v_d := round(coalesce((v_line->>'debit')::numeric,0),2);
    v_c := round(coalesce((v_line->>'credit')::numeric,0),2);
    if coalesce(v_line->>'account_id','') = '' then raise exception 'كل بند لازم يكون له حساب'; end if;
    if not exists (select 1 from accounts where id = (v_line->>'account_id')::uuid and is_active) then
      raise exception 'الحساب غير موجود أو موقوف';
    end if;
    if v_d < 0 or v_c < 0 or (v_d > 0) = (v_c > 0) then
      raise exception 'كل بند يجب أن يكون مدين أو دائن بقيمة أكبر من صفر';
    end if;
    insert into journal_entry_lines (entry_id, account_id, description, debit, credit, line_order)
    values (v_id, (v_line->>'account_id')::uuid, nullif(v_line->>'description',''), v_d, v_c, v_order);
    v_order := v_order + 1; v_td := v_td + v_d; v_tc := v_tc + v_c;
  end loop;
  if v_td <> v_tc then raise exception 'القيد غير متوازن. المدين: %, الدائن: %', v_td, v_tc; end if;
  return v_id;
end; $$;

create or replace function public.post_journal_entry(p_entry_id uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_status text; v_debit numeric; v_credit numeric;
begin
  perform assert_role('admin','accountant');
  select status into v_status from journal_entries where id = p_entry_id for update;
  if not found then raise exception 'القيد غير موجود'; end if;
  if v_status <> 'draft' then raise exception 'لا يمكن ترحيل قيد حالته %', v_status; end if;
  select coalesce(sum(debit),0), coalesce(sum(credit),0) into v_debit, v_credit
  from journal_entry_lines where entry_id = p_entry_id;
  if v_debit <> v_credit or v_debit = 0 then
    raise exception 'القيد غير متوازن. المدين: %, الدائن: %', v_debit, v_credit;
  end if;
  update journal_entries set status='posted', posted_at=now(), posted_by=auth.uid() where id = p_entry_id;
end; $$;

create or replace function public.void_journal_entry(p_entry_id uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_status text; v_ref text;
begin
  perform assert_role('admin','accountant');
  select status, reference_type into v_status, v_ref from journal_entries where id = p_entry_id for update;
  if not found then raise exception 'القيد غير موجود'; end if;
  if v_status = 'voided' then raise exception 'القيد ملغي بالفعل'; end if;
  if v_ref is not null then raise exception 'هذا قيد تلقائي. ألغِه من المصدر (الفاتورة/الدفعة)'; end if;
  update journal_entries set status = 'voided' where id = p_entry_id;
end; $$;

create or replace function public.create_expense_with_journal(p_expense jsonb) returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id uuid; v_entry uuid; v_target uuid; v_acc uuid := nullif(p_expense->>'account_id','')::uuid;
  v_amount numeric := round((p_expense->>'amount')::numeric, 2);
  v_method text := coalesce(nullif(p_expense->>'payment_method',''),'cash');
  v_date date := coalesce(nullif(p_expense->>'expense_date','')::date, current_date);
begin
  perform assert_role('admin','manager','accountant');
  if v_amount is null or v_amount <= 0 then raise exception 'قيمة المصروف يجب أن تكون أكبر من صفر'; end if;
  if v_acc is null then raise exception 'يجب اختيار حساب المصروف'; end if;
  if not exists (select 1 from accounts where id = v_acc and is_active and account_type = 'expense') then
    raise exception 'الحساب المختار ليس حساب مصروفات نشط';
  end if;
  v_target := case when v_method='cash' then get_account_id('1110') else coalesce(get_account_id('1120'), get_account_id('1110')) end;
  if v_target is null then raise exception 'حساب الخزينة/البنك غير موجود أو موقوف'; end if;
  insert into expenses (expense_date, description, amount, account_id, payment_method, reference, notes, branch_id, created_by)
  values (v_date, p_expense->>'description', v_amount, v_acc, v_method, nullif(p_expense->>'reference',''),
    nullif(p_expense->>'notes',''), nullif(p_expense->>'branch_id','')::uuid, auth.uid()) returning id into v_id;
  insert into journal_entries (entry_number, entry_date, description, reference_type, reference_id, status, posted_at, posted_by, created_by)
  values (gen_journal_number('JE-EXP'), v_date, 'مصروف: ' || coalesce(p_expense->>'description',''),
    'expense', v_id, 'posted', now(), auth.uid(), auth.uid()) returning id into v_entry;
  insert into journal_entry_lines (entry_id, account_id, debit, credit, description, line_order) values
    (v_entry, v_acc, v_amount, 0, p_expense->>'description', 0),
    (v_entry, v_target, 0, v_amount, 'دفع مصروف', 1);
  return v_id;
end; $$;

create or replace function public.delete_expense(p_expense_id uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform assert_role('admin','accountant');
  update journal_entries set status='voided'
   where reference_type='expense' and reference_id=p_expense_id and status='posted';
  delete from expenses where id = p_expense_id;
end; $$;

-- ───────── Accounting reports: run with the caller's own rights ─────────
-- Expenses are debit balances; they used to come back negative, which ADDED them to the profit.
create or replace function public.get_income_statement(p_from_date date default null, p_to_date date default null)
returns table(account_id uuid, account_code text, account_name text, account_type text, amount numeric)
language sql stable set search_path = public, pg_temp as $$
  select a.id, a.code, a.name, a.account_type,
    coalesce(sum(case when a.account_type='revenue' then l.credit-l.debit else l.debit-l.credit end)
             filter (where je.id is not null),0)::numeric
  from accounts a
  left join journal_entry_lines l on l.account_id = a.id
  left join journal_entries je on je.id = l.entry_id and je.status='posted'
    and (p_from_date is null or je.entry_date >= p_from_date) and (p_to_date is null or je.entry_date <= p_to_date)
  where a.account_type in ('revenue','expense')
  group by a.id having a.is_active or count(je.id) > 0
  order by a.account_type desc, a.code;
$$;

create or replace function public.get_balance_sheet(p_as_of_date date default null)
returns table(account_id uuid, account_code text, account_name text, account_type text, amount numeric)
language sql stable set search_path = public, pg_temp as $$
  select a.id, a.code, a.name, a.account_type,
    coalesce(sum(case when a.account_type='asset' then l.debit-l.credit else l.credit-l.debit end)
             filter (where je.id is not null),0)::numeric
  from accounts a
  left join journal_entry_lines l on l.account_id = a.id
  left join journal_entries je on je.id = l.entry_id and je.status='posted'
    and (p_as_of_date is null or je.entry_date <= p_as_of_date)
  where a.account_type in ('asset','liability','equity')
  group by a.id having a.is_active or count(je.id) > 0
  order by a.account_type, a.code;
$$;

create or replace function public.get_trial_balance(p_from_date date default null, p_to_date date default null)
returns table(account_id uuid, account_code text, account_name text, account_type text, total_debit numeric, total_credit numeric, balance numeric)
language sql stable set search_path = public, pg_temp as $$
  select a.id, a.code, a.name, a.account_type,
    coalesce(sum(l.debit) filter (where je.id is not null),0)::numeric,
    coalesce(sum(l.credit) filter (where je.id is not null),0)::numeric,
    coalesce(sum(l.debit-l.credit) filter (where je.id is not null),0)::numeric
  from accounts a
  left join journal_entry_lines l on l.account_id = a.id
  left join journal_entries je on je.id = l.entry_id and je.status='posted'
    and (p_from_date is null or je.entry_date >= p_from_date) and (p_to_date is null or je.entry_date <= p_to_date)
  group by a.id having a.is_active or count(je.id) > 0
  order by a.code;
$$;

-- The running balance now starts from what came before the period.
create or replace function public.get_general_ledger(p_account_id uuid, p_from_date date default null, p_to_date date default null)
returns table(entry_id uuid, entry_number text, entry_date date, description text, line_description text, debit numeric, credit numeric, running_balance numeric)
language sql stable set search_path = public, pg_temp as $$
  with lines as (
    select je.id, je.entry_number, je.entry_date, je.description, l.description as line_description, l.debit, l.credit,
      sum(l.debit-l.credit) over (order by je.entry_date, je.created_at, je.id, l.line_order, l.id
                                  rows unbounded preceding) as bal,
      je.created_at, l.line_order, l.id as lid
    from journal_entries je join journal_entry_lines l on l.entry_id = je.id
    where je.status='posted' and l.account_id = p_account_id and (p_to_date is null or je.entry_date <= p_to_date))
  select id, entry_number, entry_date, description, line_description, debit, credit, bal::numeric
  from lines where p_from_date is null or entry_date >= p_from_date
  order by entry_date, created_at, id, line_order, lid;
$$;

create or replace function public.get_net_profit(p_from_date date default null, p_to_date date default null) returns numeric
language sql stable set search_path = public, pg_temp as $$
  select coalesce(sum(l.credit-l.debit),0)::numeric
  from journal_entry_lines l join journal_entries je on je.id=l.entry_id join accounts a on a.id=l.account_id
  where je.status='posted' and a.account_type in ('revenue','expense')
    and (p_from_date is null or je.entry_date >= p_from_date) and (p_to_date is null or je.entry_date <= p_to_date);
$$;

create or replace function public.get_customer_statement(p_customer_id uuid, p_from_date date default null, p_to_date date default null)
returns table(entry_date date, entry_type text, reference text, description text, debit numeric, credit numeric, running_balance numeric)
language sql stable set search_path = public, pg_temp as $$
  with txn as (
    select i.invoice_date as d, 'invoice'::text as t, i.invoice_number as ref, 'فاتورة مبيعات'::text as descr,
           coalesce(i.total,0)::numeric as dr, 0::numeric as cr, i.created_at as c
    from invoices i where i.customer_id=p_customer_id and i.status in ('issued','paid','partially_paid')
    union all
    select p.payment_date, 'payment', i.invoice_number, 'دفعة - '||coalesce(p.payment_method,''), 0, p.amount, p.created_at
    from payments p join invoices i on i.id=p.invoice_id
    where i.customer_id=p_customer_id and i.status in ('issued','paid','partially_paid')),
  run as (select *, sum(dr-cr) over (order by d, c, t rows unbounded preceding) as bal from txn
          where p_to_date is null or d <= p_to_date)
  select d,t,ref,descr,dr,cr,bal::numeric from run where p_from_date is null or d >= p_from_date order by d, c, t;
$$;

alter function public.get_dashboard_metrics(date) security invoker;

-- Team statistics: managers see everyone, others see themselves.
create or replace function public.get_employee_activity_stats(p_user_id uuid default null, p_from timestamptz default null, p_to timestamptz default null)
returns table(action text, module text, total bigint, last_at timestamptz)
language sql stable security definer set search_path = public, pg_temp as $$
  select ea.action, ea.module, count(*)::bigint, max(ea.created_at) from public.employee_activities ea
  where (public.has_role('admin','manager') or ea.user_id = auth.uid())
    and (p_user_id is null or ea.user_id = p_user_id)
    and (p_from is null or ea.created_at >= p_from) and (p_to is null or ea.created_at <= p_to)
  group by 1,2 order by 3 desc;
$$;

create or replace function public.get_employee_leaderboard(p_from timestamptz default (now() - interval '7 days'), p_to timestamptz default now())
returns table(user_id uuid, full_name text, avatar_url text, total_actions bigint, invoices_created bigint, messages_sent bigint)
language sql stable security definer set search_path = public, pg_temp as $$
  select ea.user_id, u.full_name, u.avatar_url,
    count(*) filter (where ea.action in ('create','insert','update','delete','send_message')),
    count(*) filter (where ea.action in ('create','insert') and ea.module='invoices'),
    count(*) filter (where ea.action='send_message')
  from public.employee_activities ea join public.users u on u.id=ea.user_id
  where ea.created_at between p_from and p_to
    and (public.has_role('admin','manager') or ea.user_id = auth.uid())
  group by 1,2,3 order by 4 desc;
$$;

create or replace function public.get_agent_stats()
returns table(agent_id uuid, agent_name text, total_assigned bigint, open_assigned bigint, total_messages_sent bigint)
language sql stable security definer set search_path = public, pg_temp as $$
  select u.id, u.full_name, count(distinct c.id), count(distinct c.id) filter (where c.status='open'), count(m.id)
  from public.users u
  left join public.whatsapp_conversations c on c.assigned_to = u.id
  left join public.whatsapp_messages m on m.conversation_id = c.id and m.from_me
  where public.is_staff() group by u.id, u.full_name;
$$;

-- ───────── Assistant helpers ─────────
create or replace function public.ai_add_customer(p_name text, p_phone text default null, p_email text default null) returns json
language plpgsql set search_path = public, pg_temp as $$
declare new_id uuid;
begin
  if coalesce(btrim(p_name),'')='' then return json_build_object('success',false,'message','اسم العميل مطلوب'); end if;
  if exists (select 1 from customers where lower(name)=lower(btrim(p_name))) then
    return json_build_object('success',false,'message','العميل موجود بالفعل');
  end if;
  insert into customers (name, phone, email, is_active) values (btrim(p_name), p_phone, p_email, true) returning id into new_id;
  return json_build_object('success',true,'message','تم إضافة العميل بنجاح','id',new_id);
end; $$;

create or replace function public.ai_add_product(p_name text, p_selling_price numeric default 0, p_purchase_price numeric default 0) returns json
language plpgsql set search_path = public, pg_temp as $$
declare new_id uuid;
begin
  if coalesce(btrim(p_name),'')='' then return json_build_object('success',false,'message','اسم المنتج مطلوب'); end if;
  if coalesce(p_selling_price,0) < 0 or coalesce(p_purchase_price,0) < 0 then
    return json_build_object('success',false,'message','السعر لا يمكن أن يكون سالباً');
  end if;
  if exists (select 1 from products where lower(name)=lower(btrim(p_name))) then
    return json_build_object('success',false,'message','المنتج موجود بالفعل');
  end if;
  insert into products (name, selling_price, purchase_price, is_active, unit)
  values (btrim(p_name), coalesce(p_selling_price,0), coalesce(p_purchase_price,0), true, 'قطعة') returning id into new_id;
  return json_build_object('success',true,'message','تم إضافة المنتج بنجاح','id',new_id);
end; $$;

create or replace function public.ai_add_warehouse(p_name text, p_location text default null) returns json
language plpgsql set search_path = public, pg_temp as $$
declare new_id uuid;
begin
  if coalesce(btrim(p_name),'')='' then return json_build_object('success',false,'message','اسم المخزن مطلوب'); end if;
  if exists (select 1 from warehouses where lower(name)=lower(btrim(p_name))) then
    return json_build_object('success',false,'message','المخزن موجود بالفعل');
  end if;
  insert into warehouses (name, location, is_active) values (btrim(p_name), p_location, true) returning id into new_id;
  return json_build_object('success',true,'message','تم إضافة المخزن بنجاح','id',new_id);
end; $$;

-- The stock trigger moves the balance; this only records the movement.
create or replace function public.ai_add_stock(p_product_name text, p_warehouse_name text, p_quantity numeric) returns json
language plpgsql set search_path = public, pg_temp as $$
declare v_p uuid[]; v_w uuid[];
begin
  if p_quantity is null or p_quantity <= 0 then
    return json_build_object('success',false,'message','الكمية يجب أن تكون أكبر من صفر');
  end if;
  select array_agg(id) into v_p from products where lower(name)=lower(btrim(p_product_name)) and is_active;
  if v_p is null then return json_build_object('success',false,'message','المنتج غير موجود'); end if;
  if cardinality(v_p) > 1 then return json_build_object('success',false,'message','يوجد أكثر من منتج بنفس الاسم، أضف الكمية من شاشة المخزون'); end if;
  select array_agg(id) into v_w from warehouses where lower(name)=lower(btrim(p_warehouse_name)) and is_active;
  if v_w is null then return json_build_object('success',false,'message','المخزن غير موجود'); end if;
  if cardinality(v_w) > 1 then return json_build_object('success',false,'message','يوجد أكثر من مخزن بنفس الاسم'); end if;
  insert into inventory_transactions (product_id, warehouse_id, transaction_type, quantity, notes, created_by)
  values (v_p[1], v_w[1], 'in', p_quantity, 'تمت الإضافة بواسطة المساعد الذكي', auth.uid());
  return json_build_object('success',true,'message','تم إضافة المخزون بنجاح');
end; $$;

-- Goes through the same path as the invoice screen, so stock and accounting follow.
drop function if exists public.ai_create_invoice(text, text, numeric);
create or replace function public.ai_create_invoice(p_customer_name text, p_product_name text, p_quantity numeric, p_warehouse_name text default null) returns json
language plpgsql set search_path = public, pg_temp as $$
declare v_c uuid[]; v_p uuid[]; v_w uuid[]; v_names text; v_price numeric; v_id uuid; v_num text; v_total numeric;
begin
  if p_quantity is null or p_quantity <= 0 then
    return json_build_object('success',false,'message','الكمية يجب أن تكون أكبر من صفر');
  end if;
  select array_agg(id) into v_c from customers where lower(name)=lower(btrim(p_customer_name)) and is_active;
  if v_c is null then return json_build_object('success',false,'message','العميل غير موجود'); end if;
  if cardinality(v_c) > 1 then return json_build_object('success',false,'message','يوجد أكثر من عميل بنفس الاسم'); end if;
  select array_agg(id), max(selling_price) into v_p, v_price from products where lower(name)=lower(btrim(p_product_name)) and is_active;
  if v_p is null then return json_build_object('success',false,'message','المنتج غير موجود'); end if;
  if cardinality(v_p) > 1 then return json_build_object('success',false,'message','يوجد أكثر من منتج بنفس الاسم'); end if;
  select array_agg(w.id), string_agg(w.name, '، ' order by w.name) into v_w, v_names
  from inventory_stock s join warehouses w on w.id = s.warehouse_id
  where s.product_id = v_p[1] and s.quantity >= p_quantity and w.is_active
    and (coalesce(btrim(p_warehouse_name),'')='' or lower(w.name)=lower(btrim(p_warehouse_name)));
  if v_w is null then return json_build_object('success',false,'message','الكمية غير متوفرة في المخزن'); end if;
  if cardinality(v_w) > 1 then
    return json_build_object('success',false,'message','حدد المخزن. الكمية متوفرة في: ' || v_names);
  end if;
  v_id := create_invoice_with_items(
    jsonb_build_object('customer_id', v_c[1], 'invoice_date', current_date, 'due_date', current_date + 30, 'status','issued'),
    jsonb_build_array(jsonb_build_object('product_id', v_p[1], 'warehouse_id', v_w[1], 'quantity', p_quantity, 'unit_price', v_price)));
  select invoice_number, total into v_num, v_total from invoices where id = v_id;
  return json_build_object('success',true,'message','تم إنشاء الفاتورة بنجاح','invoice_number',v_num,'total',v_total);
end; $$;

-- Totals the assistant reports, computed over all rows and net of what was paid.
create or replace function public.ai_get_summary() returns json
language sql stable set search_path = public, pg_temp as $$
  select json_build_object(
    'active_products', (select count(*) from products where is_active),
    'active_customers', (select count(*) from customers where is_active),
    'unpaid_invoices_count', (select count(*) from invoices where status in ('issued','partially_paid')),
    'unpaid_invoices_total', (select coalesce(sum(total-coalesce(paid_amount,0)),0) from invoices where status in ('issued','partially_paid')));
$$;

create or replace function public.ai_get_low_stock() returns json
language sql stable set search_path = public, pg_temp as $$
  select coalesce(json_agg(t),'[]'::json) from (
    select p.name, coalesce(sum(s.quantity),0) as current_qty, p.min_stock_level as min_qty
    from products p left join inventory_stock s on s.product_id = p.id
    where p.is_active and p.min_stock_level > 0
    group by p.id having coalesce(sum(s.quantity),0) < p.min_stock_level order by 2 limit 50) t;
$$;

create or replace function public.ai_get_top_customers() returns json
language sql stable set search_path = public, pg_temp as $$
  select coalesce(json_agg(t),'[]'::json) from (
    select c.name, sum(i.total) as total from invoices i join customers c on c.id = i.customer_id
    where i.status in ('issued','paid','partially_paid') group by c.id order by 2 desc limit 5) t;
$$;

-- ───────── Fixed search_path everywhere, and who may call what ─────────
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname, p.prorettype = 'trigger'::regtype as is_trg
           from pg_proc p where p.pronamespace='public'::regnamespace and p.prokind='f'
             and p.proowner = current_user::regrole
             and not exists (select 1 from pg_depend d where d.objid=p.oid and d.deptype='e')
  loop
    execute format('alter function %s set search_path = public, pg_temp', f.sig);
    execute format('revoke execute on function %s from public, anon', f.sig);
    if f.is_trg or f.proname in ('create_invoice_journal','create_payment_journal','void_invoice_journal',
        'apply_invoice_items','set_invoice_totals','restore_invoice_stock') then
      execute format('revoke execute on function %s from authenticated', f.sig);
    else
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;
alter default privileges in schema public revoke execute on functions from public, anon;
alter default privileges revoke execute on functions from public;

-- ───────── Nothing is readable or writable without signing in ─────────
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;
alter view public.unified_activity set (security_invoker = true);
