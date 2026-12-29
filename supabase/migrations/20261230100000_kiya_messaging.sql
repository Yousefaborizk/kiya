-- WhatsApp / Facebook inbox: media, delivery status, unread counters, access.
-- Must be applied before the new gateway (whatsapp-server/) is deployed.

-- ── Columns ────────────────────────────────────────────────────────────────
alter table whatsapp_conversations
  add column if not exists wa_user_id text,
  add column if not exists unread_count integer not null default 0,
  add column if not exists last_inbound_at timestamptz;
alter table facebook_conversations
  add column if not exists unread_count integer not null default 0,
  add column if not exists last_inbound_at timestamptz;

alter table whatsapp_messages
  add column if not exists attachments jsonb not null default '[]'::jsonb,
  add column if not exists status text,
  add column if not exists error_text text;
alter table facebook_messages
  add column if not exists message_type text not null default 'text',
  add column if not exists status text,
  add column if not exists error_text text;

do $$ begin
  alter table whatsapp_messages add constraint whatsapp_messages_status_check
    check (status is null or status in ('sent','delivered','read','failed'));
  alter table facebook_messages add constraint facebook_messages_status_check
    check (status is null or status in ('sent','delivered','read','failed'));
exception when duplicate_object then null; end $$;

create unique index if not exists idx_wa_conv_wa_user_id on whatsapp_conversations(wa_user_id) where wa_user_id is not null;

-- The number is configured on the gateway, so whatsapp_installations is empty and
-- this key made every first message from a new WhatsApp contact fail.
alter table whatsapp_conversations drop constraint if exists whatsapp_conversations_phone_number_id_fkey;

-- ── Functions used only by the gateway (service_role) ─────────────────────
create or replace function gateway_org(p_channel text, p_account text, p_default uuid default null)
returns uuid language plpgsql stable set search_path to 'public','pg_temp' as $$
declare v uuid;
begin
  if p_channel = 'whatsapp' then
    select org_id into v from whatsapp_installations where phone_number_id = p_account;
  else
    select org_id into v from facebook_installations where page_id = p_account;
  end if;
  if v is null then select id into v from organizations where id = p_default; end if;
  -- Every sign-up creates its own organization, so "the first one" is wrong. The
  -- super admin's company is used, and only when there is exactly one.
  if v is null then
    select case when count(*) = 1 then min(o.id::text)::uuid end into v
    from organizations o join users u on u.id = o.owner_id join roles r on r.id = u.role_id where r.name = 'super_admin';
  end if;
  if v is null then raise exception 'No organization is linked to this % account', p_channel; end if;
  return v;
end $$;

create or replace function gateway_save_message(
  p_channel text, p_account text, p_contact text, p_message_id text, p_from_me boolean,
  p_content text, p_type text default 'text', p_attachments jsonb default '[]'::jsonb,
  p_name text default null, p_wa_user_id text default null, p_sender uuid default null,
  p_at timestamptz default now(), p_default_org uuid default null)
returns jsonb language plpgsql set search_path to 'public','pg_temp' as $$
declare
  v_org uuid; v_conv uuid; v_id uuid; v_new boolean;
  v_at timestamptz := least(coalesce(p_at, now()), now());
  v_preview text := left(coalesce(p_content, ''), 100);
begin
  if p_channel not in ('whatsapp','facebook') then raise exception 'Unknown channel'; end if;
  if p_message_id is null or coalesce(p_contact, p_wa_user_id) is null then raise exception 'Message id and contact are required'; end if;
  if v_preview = '' then
    v_preview := case p_type when 'image' then '📷 صورة' when 'video' then '🎬 فيديو' when 'audio' then '🎤 رسالة صوتية'
      when 'document' then '📄 ملف' when 'file' then '📄 ملف' when 'sticker' then 'ملصق' when 'location' then '📍 موقع' else 'رسالة' end;
  end if;

  if p_channel = 'whatsapp' then
    select id, org_id into v_conv, v_org from whatsapp_conversations
      where customer_phone = p_contact or (p_wa_user_id is not null and wa_user_id = p_wa_user_id)
      order by (customer_phone = p_contact) desc nulls last limit 1;
    v_org := coalesce(v_org, gateway_org(p_channel, p_account, p_default_org));
    if v_conv is null then
      insert into whatsapp_conversations(customer_phone, customer_name, wa_user_id, phone_number_id, org_id, status, last_message_at)
      values (coalesce(p_contact, p_wa_user_id), p_name, p_wa_user_id, p_account, v_org, 'open', v_at)
      on conflict (customer_phone) do update set updated_at = now() returning id into v_conv;
    end if;
    insert into whatsapp_messages(conversation_id, message_id, from_me, content, message_type, attachments, timestamp, org_id, sender_id, status)
    values (v_conv, p_message_id, p_from_me, p_content, p_type, coalesce(p_attachments,'[]'), v_at, v_org, p_sender, case when p_from_me then 'sent' end)
    on conflict (message_id) do nothing returning id into v_id;
    v_new := v_id is not null;
    if not v_new then
      update whatsapp_messages set sender_id = coalesce(sender_id, p_sender),
        attachments = case when attachments = '[]'::jsonb then coalesce(p_attachments,'[]') else attachments end
      where message_id = p_message_id returning id, conversation_id into v_id, v_conv;
    end if;
    -- An existing WhatsApp id can already belong to another row, so it is only filled when free.
    update whatsapp_conversations c set
      org_id = coalesce(c.org_id, v_org),
      phone_number_id = coalesce(c.phone_number_id, p_account),
      customer_name = case when not p_from_me and p_name is not null and coalesce(c.customer_name,'') in ('', 'Agent', c.customer_phone) then p_name else c.customer_name end,
      wa_user_id = case when c.wa_user_id is null and p_wa_user_id is not null
        and not exists (select 1 from whatsapp_conversations o where o.wa_user_id = p_wa_user_id) then p_wa_user_id else c.wa_user_id end,
      last_message_preview = case when v_new and v_at >= coalesce(c.last_message_at, v_at) then v_preview else c.last_message_preview end,
      last_message_at = case when v_new then greatest(c.last_message_at, v_at) else c.last_message_at end,
      last_inbound_at = case when v_new and not p_from_me then greatest(c.last_inbound_at, v_at) else c.last_inbound_at end,
      unread_count = case when not v_new then c.unread_count when p_from_me then 0 else c.unread_count + 1 end,
      status = case when v_new and not p_from_me then 'open' else c.status end
    where c.id = v_conv;
    update whatsapp_messages set org_id = v_org where conversation_id = v_conv and org_id is null;
  else
    select id, org_id into v_conv, v_org from facebook_conversations where page_id = p_account and psid = p_contact;
    v_org := coalesce(v_org, gateway_org(p_channel, p_account, p_default_org));
    if v_conv is null then
      insert into facebook_conversations(page_id, psid, customer_name, org_id, status, last_message_at)
      values (p_account, p_contact, p_name, v_org, 'open', v_at)
      on conflict (page_id, psid) do update set updated_at = now() returning id into v_conv;
    end if;
    insert into facebook_messages(conversation_id, message_id, from_me, content, message_type, attachments, timestamp, org_id, sender_id, status)
    values (v_conv, p_message_id, p_from_me, p_content, p_type, coalesce(p_attachments,'[]'), v_at, v_org, p_sender, case when p_from_me then 'sent' end)
    on conflict (message_id) do nothing returning id into v_id;
    v_new := v_id is not null;
    if not v_new then
      update facebook_messages set sender_id = coalesce(sender_id, p_sender),
        attachments = case when attachments = '[]'::jsonb then coalesce(p_attachments,'[]') else attachments end
      where message_id = p_message_id returning id, conversation_id into v_id, v_conv;
    end if;
    update facebook_conversations c set
      org_id = coalesce(c.org_id, v_org),
      customer_name = case when not p_from_me and p_name is not null and coalesce(c.customer_name,'') in ('', 'Agent', 'عميل فيسبوك') then p_name else c.customer_name end,
      last_message_preview = case when v_new and v_at >= coalesce(c.last_message_at, v_at) then v_preview else c.last_message_preview end,
      last_message_at = case when v_new then greatest(c.last_message_at, v_at) else c.last_message_at end,
      last_inbound_at = case when v_new and not p_from_me then greatest(c.last_inbound_at, v_at) else c.last_inbound_at end,
      unread_count = case when not v_new then c.unread_count when p_from_me then 0 else c.unread_count + 1 end,
      status = case when v_new and not p_from_me then 'open' else c.status end
    where c.id = v_conv;
    update facebook_messages set org_id = v_org where conversation_id = v_conv and org_id is null;
  end if;
  return jsonb_build_object('id', v_id, 'conversation_id', v_conv, 'org_id', v_org, 'is_new', v_new);
end $$;

create or replace function gateway_status_rank(p text) returns integer language sql immutable
set search_path to 'public','pg_temp' as
$$ select case p when 'sent' then 1 when 'delivered' then 2 when 'read' then 3 when 'failed' then 4 else 0 end $$;

-- Statuses can arrive out of order, so a message only ever moves forward.
create or replace function gateway_set_status(p_channel text, p_message_id text, p_status text, p_error text default null)
returns boolean language plpgsql set search_path to 'public','pg_temp' as $$
declare n integer;
begin
  execute format('update %I set status = case when gateway_status_rank($2) > gateway_status_rank(status) then $2 else status end,
    error_text = coalesce($3, error_text) where message_id = $1 and from_me',
    case p_channel when 'whatsapp' then 'whatsapp_messages' else 'facebook_messages' end) using p_message_id, p_status, p_error;
  get diagnostics n = row_count;
  return n > 0;
end $$;

-- Messenger reports "everything up to this time" instead of one message.
create or replace function gateway_set_watermark(p_page text, p_psid text, p_status text, p_until timestamptz)
returns integer language plpgsql set search_path to 'public','pg_temp' as $$
declare n integer;
begin
  update facebook_messages m set status = p_status
  from facebook_conversations c
  where c.id = m.conversation_id and c.page_id = p_page and c.psid = p_psid and m.from_me
    and m.timestamp <= p_until and gateway_status_rank(p_status) > gateway_status_rank(m.status);
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function gateway_set_attachments(p_channel text, p_id uuid, p_attachments jsonb)
returns void language plpgsql set search_path to 'public','pg_temp' as $$
begin
  execute format('update %I set attachments = $2 where id = $1',
    case p_channel when 'whatsapp' then 'whatsapp_messages' else 'facebook_messages' end) using p_id, p_attachments;
end $$;

-- Who is calling, and which conversation may they answer?
create or replace function gateway_authorize(p_user uuid, p_channel text default null, p_contact text default null, p_conversation uuid default null)
returns jsonb language plpgsql stable set search_path to 'public','pg_temp' as $$
declare v_role text; v_conv record; v_orgs uuid[];
begin
  select r.name into v_role from users u join roles r on r.id = u.role_id where u.id = p_user and coalesce(u.is_active, true);
  select coalesce(array_agg(org_id), '{}') into v_orgs from memberships where user_id = p_user;
  if v_role is null or cardinality(v_orgs) = 0 then return jsonb_build_object('allowed', false); end if;
  if p_channel is null then
    return jsonb_build_object('allowed', true, 'role', v_role, 'orgs', to_jsonb(v_orgs),
      'can_write', v_role in ('super_admin','admin','manager','accountant','employee'));
  end if;
  if p_channel = 'whatsapp' then
    select id, org_id, assigned_to, customer_phone contact, wa_user_id into v_conv from whatsapp_conversations
    where (p_conversation is not null and id = p_conversation) or (p_conversation is null and customer_phone = p_contact);
  else
    select id, org_id, assigned_to, psid contact, null::text wa_user_id into v_conv from facebook_conversations
    where (p_conversation is not null and id = p_conversation) or (p_conversation is null and psid = p_contact)
    order by last_message_at desc nulls last limit 1;
  end if;
  return jsonb_build_object('allowed', true, 'role', v_role, 'orgs', to_jsonb(v_orgs),
    'can_write', v_role in ('super_admin','admin','manager','accountant','employee'),
    'conversation_id', case when v_conv.org_id = any(v_orgs) or (v_conv.org_id is null and v_role in ('super_admin','admin')) then v_conv.id end,
    'org_id', v_conv.org_id, 'contact', v_conv.contact, 'wa_user_id', v_conv.wa_user_id,
    'locked', v_conv.assigned_to is not null and v_conv.assigned_to <> p_user);
end $$;

do $$ declare f text; begin
  for f in select oid::regprocedure::text from pg_proc where pronamespace = 'public'::regnamespace and proname like 'gateway\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;

-- ── Access ────────────────────────────────────────────────────────────────
-- Messages, comments and conversations are written by the gateway. The app reads
-- them and may only update a conversation (assign, close, mark as read).
drop policy if exists wa_conv_all_own on whatsapp_conversations;
drop policy if exists fb_conv_all_own on facebook_conversations;
drop policy if exists wa_msg_all_own on whatsapp_messages;
drop policy if exists fb_msg_all_own on facebook_messages;
drop policy if exists social_comments_all_own on social_comments;
do $$ declare t text; v text := '(select is_staff()) and (org_id in (select user_org_ids()) or (org_id is null and (select is_admin())))'; begin
  foreach t in array array['whatsapp_conversations','facebook_conversations','whatsapp_messages','facebook_messages','social_comments'] loop
    execute format('drop policy if exists %I on %I', t||'_select', t);
    execute format('create policy %I on %I for select to authenticated using (%s)', t||'_select', t, v);
    execute format('revoke insert, delete, truncate on %I from authenticated', t);
  end loop;
  foreach t in array array['whatsapp_conversations','facebook_conversations'] loop
    execute format('drop policy if exists %I on %I', t||'_update', t);
    execute format('create policy %I on %I for update to authenticated using (%s and (select has_role(''admin'',''manager'',''accountant'',''employee''))) with check (%s)', t||'_update', t, v, v);
  end loop;
  foreach t in array array['whatsapp_messages','facebook_messages','social_comments'] loop
    execute format('revoke update on %I from authenticated', t);
  end loop;
end $$;

-- Members could read the stored access tokens of the linked accounts.
revoke select on whatsapp_installations, facebook_installations from authenticated;
grant select (id, org_id, waba_id, phone_number_id, display_phone, token_expires_at, created_at) on whatsapp_installations to authenticated;
grant select (id, org_id, page_id, page_name, token_expires_at, created_at) on facebook_installations to authenticated;

-- Every sign-up starts in a company of its own. When an admin gives someone a role,
-- that person joins the admin's company, otherwise they would never see the inbox.
create or replace function add_staff_membership() returns trigger language plpgsql security definer
set search_path to 'public','pg_temp' as $$
begin
  if new.role_id is not null and auth.uid() is not null and auth.uid() <> new.id then
    insert into memberships(org_id, user_id, role) select org_id, new.id, 'member' from memberships where user_id = auth.uid()
    on conflict (org_id, user_id) do nothing;
  end if;
  return new;
end $$;
revoke all on function add_staff_membership() from public, anon, authenticated;
drop trigger if exists trg_add_staff_membership on users;
create trigger trg_add_staff_membership after insert or update of role_id on users for each row execute function add_staff_membership();

-- ── Notifications: an unassigned conversation now reaches the whole team ──
create or replace function notify_chat_team(p_org uuid, p_assigned uuid, p_kind text, p_title text, p_name text, p_conversation uuid)
returns void language sql security definer set search_path to 'public','pg_temp' as $$
  insert into notifications(user_id, type, title, body, icon, reference_type, reference_id)
  select u.id, p_kind, p_title, 'من: ' || coalesce(p_name, ''), p_kind, p_kind || '_conversation', p_conversation
  from users u
  where u.role_id is not null and coalesce(u.is_active, true)
    and (u.id = p_assigned or (p_assigned is null and exists (select 1 from memberships m where m.user_id = u.id and m.org_id = p_org)))
    -- One unread notification per conversation is enough.
    and not exists (select 1 from notifications n where n.user_id = u.id and n.reference_id = p_conversation and not n.is_read);
$$;
revoke all on function notify_chat_team(uuid, uuid, text, text, text, uuid) from public, anon, authenticated;

create or replace function notify_whatsapp_message() returns trigger language plpgsql security definer
set search_path to 'public','pg_temp' as $$
begin
  if not coalesce(new.from_me, false) then
    perform notify_chat_team(coalesce(c.org_id, new.org_id), c.assigned_to, 'whatsapp', 'رسالة واتساب جديدة', coalesce(c.customer_name, c.customer_phone), c.id)
    from whatsapp_conversations c where c.id = new.conversation_id;
  end if;
  return new;
end $$;
create or replace function notify_facebook_message() returns trigger language plpgsql security definer
set search_path to 'public','pg_temp' as $$
begin
  if not coalesce(new.from_me, false) then
    perform notify_chat_team(coalesce(c.org_id, new.org_id), c.assigned_to, 'facebook', 'رسالة فيسبوك جديدة', coalesce(c.customer_name, c.psid), c.id)
    from facebook_conversations c where c.id = new.conversation_id;
  end if;
  return new;
end $$;

-- ── Saved replies ─────────────────────────────────────────────────────────
create table if not exists chat_quick_replies (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references organizations(id) on delete cascade,
  body text not null check (length(trim(body)) between 1 and 1000),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists idx_chat_quick_replies_org on chat_quick_replies(org_id);
alter table chat_quick_replies enable row level security;
revoke all on chat_quick_replies from anon;
grant select, insert, delete on chat_quick_replies to authenticated;
grant all on chat_quick_replies to service_role;
drop policy if exists chat_quick_replies_select on chat_quick_replies;
drop policy if exists chat_quick_replies_insert on chat_quick_replies;
drop policy if exists chat_quick_replies_delete on chat_quick_replies;
create policy chat_quick_replies_select on chat_quick_replies for select to authenticated using ((select is_staff()) and org_id in (select user_org_ids()));
create policy chat_quick_replies_insert on chat_quick_replies for insert to authenticated with check ((select has_role('admin','manager','accountant','employee')) and org_id in (select user_org_ids()));
create policy chat_quick_replies_delete on chat_quick_replies for delete to authenticated using ((select has_role('admin','manager')) and org_id in (select user_org_ids()));

-- ── Team figures: both channels, counted by who actually sent the message ─
create or replace function get_agent_stats()
returns table(agent_id uuid, agent_name text, total_assigned bigint, open_assigned bigint, total_messages_sent bigint)
language sql stable security definer set search_path to 'public','pg_temp' as $$
  with conv as (select assigned_to, status from whatsapp_conversations union all select assigned_to, status from facebook_conversations),
       msg as (select sender_id from whatsapp_messages where from_me union all select sender_id from facebook_messages where from_me)
  select u.id, u.full_name,
    (select count(*) from conv where assigned_to = u.id),
    (select count(*) from conv where assigned_to = u.id and status = 'open'),
    (select count(*) from msg where sender_id = u.id)
  from users u where (select is_staff()) and u.role_id is not null;
$$;

-- ── Private storage for chat files ────────────────────────────────────────
insert into storage.buckets(id, name, public, file_size_limit) values ('chat-media','chat-media', false, 26214400)
on conflict (id) do nothing;
drop policy if exists chat_media_select on storage.objects;
create policy chat_media_select on storage.objects for select to authenticated
  using (bucket_id = 'chat-media' and (select public.is_staff())
    and (storage.foldername(name))[1] in (select o::text from public.user_org_ids() o));
