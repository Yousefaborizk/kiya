// Creates staff accounts and resets their passwords. Both need the service key,
// so they run here and only for a signed-in admin.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { errorResponse, handleCors, successResponse } from '../_shared/cors.ts';

const ELEVATED = ['super_admin', 'admin'];
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const MIN_PASSWORD = 8;

const text = (v: unknown) => (typeof v === 'string' ? v.trim() : '');

Deno.serve(async (req) => {
  const preflight = handleCors(req);
  if (preflight) return preflight;
  if (req.method !== 'POST') return errorResponse('method_not_allowed', 405);

  try {
    const url = Deno.env.get('SUPABASE_URL')!;
    const authorization = req.headers.get('Authorization') ?? '';
    const caller = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false },
    });
    const { data: { user } } = await caller.auth.getUser(authorization.replace(/^Bearer\s+/i, ''));
    if (!user) return errorResponse('not_signed_in', 401);

    const { data: callerRole } = await caller.rpc('get_current_user_role');
    if (!ELEVATED.includes(callerRole)) return errorResponse('not_allowed', 403);

    const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
      auth: { persistSession: false },
    });
    const body = await req.json().catch(() => ({}));
    const password = typeof body.password === 'string' ? body.password : '';

    if (body.action === 'create') {
      const email = text(body.email).toLowerCase();
      const fullName = text(body.full_name);
      if (!EMAIL.test(email)) return errorResponse('invalid_email', 400);
      if (!fullName) return errorResponse('name_required', 400);
      if (password.length < MIN_PASSWORD) return errorResponse('weak_password', 400);

      const { data: role } = await admin.from('roles').select('id, name').eq('id', text(body.role_id)).maybeSingle();
      if (!role) return errorResponse('role_required', 400);
      if (ELEVATED.includes(role.name) && callerRole !== 'super_admin') return errorResponse('super_admin_only', 403);

      const { data: membership } = await admin.from('memberships').select('org_id')
        .eq('user_id', user.id).order('created_at').limit(1).maybeSingle();
      if (!membership) return errorResponse('no_company', 409);

      const { data: created, error } = await admin.auth.admin.createUser({
        email,
        password,
        email_confirm: true,
        user_metadata: { full_name: fullName },
        app_metadata: { organization_id: membership.org_id, inbox_access: body.inbox_access === true },
      });
      if (error || !created.user) {
        const taken = error?.code === 'email_exists';
        return errorResponse(taken ? 'email_exists' : (error?.message ?? 'create_failed'), taken ? 409 : 400);
      }

      const { error: profileError } = await admin.from('users').update({
        role_id: role.id,
        phone: text(body.phone) || null,
        department_id: text(body.department_id) || null,
        branch_id: text(body.branch_id) || null,
      }).eq('id', created.user.id);
      if (profileError) {
        // Without its role the account is useless, so it is not left behind.
        await admin.auth.admin.deleteUser(created.user.id);
        return errorResponse(profileError.message, 400);
      }
      return successResponse({ id: created.user.id }, 201);
    }

    if (body.action === 'reset_password') {
      if (password.length < MIN_PASSWORD) return errorResponse('weak_password', 400);
      const { data: target } = await admin.from('users').select('id, roles(name)').eq('id', text(body.user_id)).maybeSingle();
      if (!target) return errorResponse('user_not_found', 404);
      const targetRole = (target.roles as unknown as { name: string } | null)?.name ?? '';
      if (ELEVATED.includes(targetRole) && callerRole !== 'super_admin' && target.id !== user.id) {
        return errorResponse('super_admin_only', 403);
      }
      const { error } = await admin.auth.admin.updateUserById(target.id, { password });
      if (error) return errorResponse(error.message, 400);
      return successResponse({});
    }

    return errorResponse('unknown_action', 400);
  } catch (e) {
    console.error('admin-users', e);
    return errorResponse('server_error', 500);
  }
});
