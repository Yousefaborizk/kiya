// Writes, or rewrites, the message for one company when someone asks for it.
import { handleCors, successResponse, errorResponse } from '../_shared/cors.ts';
import { validateRequired, validateOptionalString, toAppError } from '../_shared/core.ts';
import { requireEditor, serviceClient } from '../_shared/auth.ts';
import { AIUnavailableError } from '../_shared/ai_client.ts';
import { newUsage, writeMessages } from '../_shared/hunter_messages.ts';

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;
  try {
    const userId = await requireEditor(req);
    if (userId instanceof Response) return userId;
    const body = await req.json().catch(() => null);
    const leadId = validateRequired(body?.lead_id, 'lead_id');
    const language = validateOptionalString(body?.language, 'language', 5) ?? undefined;

    const db = serviceClient();
    const { data: lead } = await db.from('hunter_leads').select('*, hunter_jobs!hunter_leads_job_id_fkey(*)')
      .eq('id', leadId).eq('user_id', userId).maybeSingle();
    if (!lead) return errorResponse('Company not found', 404);

    const job = lead.hunter_jobs;
    const usage = newUsage(job.usage);
    const written = await writeMessages(db, job, [lead], usage, Date.now() + 60_000, language);
    await db.from('hunter_jobs').update({ usage }).eq('id', job.id);
    return successResponse({ lead_id: leadId, message: written.get(leadId) });
  } catch (err) {
    if (err instanceof AIUnavailableError) return errorResponse(err.message, 503, 'ai_quota');
    const e = toAppError(err);
    return errorResponse(e.message, e.statusCode);
  }
});
