import { createClient } from 'npm:@supabase/supabase-js@2';
import { errorResponse } from './cors.ts';

export function serviceClient() {
  return createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
}

/** The signed-in user's id if their role may work with customers, otherwise the refusal to send back. */
export async function requireEditor(req: Request): Promise<string | Response> {
  const header = req.headers.get('Authorization');
  if (!header) return errorResponse('Missing authorization header', 401, 'signed_out');
  const client = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: header } },
  });
  const { data: { user }, error } = await client.auth.getUser(header.replace(/^Bearer\s+/i, ''));
  if (error || !user) return errorResponse('Invalid session', 401, 'signed_out');
  const { data: allowed, error: roleError } = await client.rpc('has_role', {
    p_roles: ['admin', 'manager', 'accountant', 'employee'],
  });
  if (roleError) return errorResponse(`Role check failed: ${roleError.message}`, 500);
  if (!allowed) return errorResponse('Your role cannot use this feature', 403, 'not_allowed');
  return user.id;
}

/** Keeps working after the response was sent. */
export function inBackground(work: Promise<unknown>) {
  const safe = work.catch((e) => console.error(JSON.stringify({ message: 'Background work failed', error: String(e) })));
  // deno-lint-ignore no-explicit-any
  (globalThis as any).EdgeRuntime?.waitUntil(safe);
}
