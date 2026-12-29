-- Part 2: row level security by role.
do $$
declare r record; u text; c text;
  fix constant text := '(?<!select )((auth\.uid|is_admin|is_super_admin|get_current_user_role)\(\))';
begin
  for r in select * from pg_policies where schemaname='public' loop
    -- Open or duplicate policies go; the replacements are below.
    if r.tablename in ('accounts','journal_entries','journal_entry_lines','expenses','employees','product_images',
        'warehouses','inventory_stock','inventory_transactions','invoices','invoice_items','payments','customers',
        'products','product_categories','audit_logs','organizations','settings','facebook_conversations','facebook_messages')
       or r.policyname like 'users\_own\_%' or r.policyname in ('users_select_admin','own_messages_insert') then
      execute format('drop policy %I on public.%I', r.policyname, r.tablename);
    else
      -- Same rule, signed-in users only, evaluated once per query instead of once per row.
      u := regexp_replace(r.qual, fix, '(select \1)', 'gi');
      c := regexp_replace(r.with_check, fix, '(select \1)', 'gi');
      execute format('alter policy %I on public.%I to authenticated', r.policyname, r.tablename)
        || coalesce(' using ('||u||')','') || coalesce(' with check ('||c||')','');
    end if;
  end loop;
end $$;
set local search_path = public;
create policy customers_select on customers for SELECT to authenticated using ((select is_staff()));
create policy products_select on products for SELECT to authenticated using ((select is_staff()));
create policy product_categories_select on product_categories for SELECT to authenticated using ((select is_staff()));
create policy product_images_select on product_images for SELECT to authenticated using ((select is_staff()));
create policy warehouses_select on warehouses for SELECT to authenticated using ((select is_staff()));
create policy inventory_stock_select on inventory_stock for SELECT to authenticated using ((select is_staff()));
create policy inventory_transactions_select on inventory_transactions for SELECT to authenticated using ((select is_staff()));
create policy invoices_select on invoices for SELECT to authenticated using ((select is_staff()));
create policy invoice_items_select on invoice_items for SELECT to authenticated using ((select is_staff()));
create policy payments_select on payments for SELECT to authenticated using ((select is_staff()));
create policy settings_select on settings for SELECT to authenticated using ((select is_staff()));
create policy customers_insert on customers for INSERT to authenticated with check ((select has_role('admin','manager','accountant','employee')));
create policy customers_update on customers for UPDATE to authenticated using ((select has_role('admin','manager','accountant','employee'))) with check ((select has_role('admin','manager','accountant','employee')));
create policy customers_delete on customers for DELETE to authenticated using ((select is_admin()));
create policy products_insert on products for INSERT to authenticated with check ((select has_role('admin','manager','employee')));
create policy products_update on products for UPDATE to authenticated using ((select has_role('admin','manager','employee'))) with check ((select has_role('admin','manager','employee')));
create policy products_delete on products for DELETE to authenticated using ((select is_admin()));
create policy product_images_insert on product_images for INSERT to authenticated with check ((select has_role('admin','manager','employee')));
create policy product_images_update on product_images for UPDATE to authenticated using ((select has_role('admin','manager','employee'))) with check ((select has_role('admin','manager','employee')));
create policy product_images_delete on product_images for DELETE to authenticated using ((select has_role('admin','manager','employee')));
create policy product_categories_insert on product_categories for INSERT to authenticated with check ((select has_role('admin','manager')));
create policy product_categories_update on product_categories for UPDATE to authenticated using ((select has_role('admin','manager'))) with check ((select has_role('admin','manager')));
create policy product_categories_delete on product_categories for DELETE to authenticated using ((select is_admin()));
create policy warehouses_insert on warehouses for INSERT to authenticated with check ((select has_role('admin','manager')));
create policy warehouses_update on warehouses for UPDATE to authenticated using ((select has_role('admin','manager'))) with check ((select has_role('admin','manager')));
create policy warehouses_delete on warehouses for DELETE to authenticated using ((select is_admin()));
-- Balances change only through movements; invoices and payments only through their functions.
create policy inventory_transactions_insert on inventory_transactions for INSERT to authenticated with check ((select has_role('admin','manager','employee')) and reference_type is null and reference_id is null and (created_by is null or created_by = (select auth.uid())));
create policy accounts_select on accounts for SELECT to authenticated using ((select has_role('admin','manager','accountant')));
create policy accounts_insert on accounts for INSERT to authenticated with check ((select has_role('admin','accountant')));
create policy accounts_update on accounts for UPDATE to authenticated using ((select has_role('admin','accountant'))) with check ((select has_role('admin','accountant')));
create policy accounts_delete on accounts for DELETE to authenticated using ((select is_admin()) and not coalesce(is_system,false));
create policy journal_entries_select on journal_entries for SELECT to authenticated using ((select has_role('admin','manager','accountant')));
create policy journal_entries_delete_draft on journal_entries for DELETE to authenticated using ((select has_role('admin','accountant')) and status = 'draft' and reference_type is null);
create policy journal_entry_lines_select on journal_entry_lines for SELECT to authenticated using ((select has_role('admin','manager','accountant')));
create policy expenses_select on expenses for SELECT to authenticated using ((select has_role('admin','manager','accountant')));
create policy employees_select on employees for SELECT to authenticated using ((select has_role('admin','manager','accountant')) or user_id = (select auth.uid()));
create policy employees_insert on employees for INSERT to authenticated with check ((select is_admin()));
create policy employees_update on employees for UPDATE to authenticated using ((select is_admin())) with check ((select is_admin()));
create policy employees_delete on employees for DELETE to authenticated using ((select is_admin()));
create policy settings_insert on settings for INSERT to authenticated with check ((select is_super_admin()));
create policy settings_update on settings for UPDATE to authenticated using ((select is_super_admin())) with check ((select is_super_admin()));
create policy settings_delete on settings for DELETE to authenticated using ((select is_super_admin()));
create policy audit_logs_select on audit_logs for SELECT to authenticated using ((select is_admin()));
create policy audit_logs_insert on audit_logs for INSERT to authenticated with check (user_id = (select auth.uid()));
create policy organizations_select on organizations for SELECT to authenticated using (id in (select user_org_ids()));
create policy organizations_update on organizations for UPDATE to authenticated using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
-- A message can only be added to a conversation that belongs to its writer.
create policy own_messages_insert on ai_messages for INSERT to authenticated with check (user_id = (select auth.uid()) and exists (select 1 from public.ai_conversations c where c.id = conversation_id and c.user_id = (select auth.uid())));
-- Older Facebook conversations carry no organization; only an admin sees those.
create policy fb_conv_all_own on facebook_conversations for ALL to authenticated using (org_id in (select user_org_ids()) or (org_id is null and (select is_admin()))) with check (org_id in (select user_org_ids()) or (org_id is null and (select is_admin())));
create policy fb_msg_all_own on facebook_messages for ALL to authenticated using (org_id in (select user_org_ids()) or (org_id is null and (select is_admin()))) with check (org_id in (select user_org_ids()) or (org_id is null and (select is_admin())));

-- Live updates for the screens that already listen to these tables.
do $$ declare t text; begin
  foreach t in array array['social_comments','employee_activities'] loop
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- Indexes for the joins and filters the app uses.

do $$ declare x text; begin
  foreach x in array array['invoices.customer_id','invoices.invoice_date','invoices.branch_id','invoice_items.invoice_id','invoice_items.product_id','invoice_items.warehouse_id','payments.invoice_id','payments.payment_date','ai_messages.conversation_id','ai_messages.user_id','ai_conversations.user_id','whatsapp_messages.conversation_id','whatsapp_messages.sender_id','whatsapp_conversations.assigned_to','whatsapp_conversations.phone_number_id','facebook_messages.sender_id','expenses.account_id','employees.job_title_id','job_titles.department_id','departments.manager_id','departments.branch_id','users.branch_id','users.organization_id','warehouses.branch_id','warehouses.manager_id','customers.branch_id','journal_entries.branch_id','organizations.owner_id','social_comments.replied_by'] loop
    execute format('create index if not exists %I on public.%I (%I)', 'idx_'||replace(x,'.','_'), split_part(x,'.',1), split_part(x,'.',2));
  end loop;
end $$;
create unique index if not exists uq_journal_live_reference on public.journal_entries (reference_type, reference_id) where reference_id is not null and status <> 'voided';
