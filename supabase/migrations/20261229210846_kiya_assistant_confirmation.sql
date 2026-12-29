-- The assistant proposes changes; they are stored here until the user confirms them.
alter table public.ai_messages add column if not exists pending_action jsonb;

-- Hands over a proposal once and clears it in the same step.
create or replace function public.ai_claim_action(p_message_id uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v jsonb;
begin
  select pending_action into v from ai_messages
   where id = p_message_id and user_id = auth.uid() and pending_action is not null for update;
  if v is null then return null; end if;
  update ai_messages set pending_action = null where id = p_message_id;
  return v;
end; $$;
revoke execute on function public.ai_claim_action(uuid) from public, anon;
grant execute on function public.ai_claim_action(uuid) to authenticated;
