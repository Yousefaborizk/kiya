// Continues a search. Called by the database every minute while one is due (hunter_tick),
// and by the app when someone retries a search that failed or is incomplete.
import { handleCors, successResponse, errorResponse } from '../_shared/cors.ts';
import { validateRequired, toAppError } from '../_shared/core.ts';
import { inBackground, requireEditor, serviceClient } from '../_shared/auth.ts';
import { runNext } from '../_shared/hunter_worker.ts';

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;
  try {
    const db = serviceClient();

    const key = req.headers.get('x-hunter-key');
    if (key) {
      const { data: ok, error } = await db.rpc('hunter_worker_key_ok', { p_key: key });
      if (error || !ok) return errorResponse('Invalid key', 401);
      inBackground(runNext(db, null));
      return successResponse({ started: true }, 202);
    }

    const userId = await requireEditor(req);
    if (userId instanceof Response) return userId;
    const body = await req.json().catch(() => null);
    const jobId = validateRequired(body?.job_id, 'job_id');
    const { data: job } = await db.from('hunter_jobs').select('id, status, state_code, queries_done, search_plan, leads_count')
      .eq('id', jobId).eq('user_id', userId).maybeSingle();
    if (!job) return errorResponse('Job not found', 404);

    const { count: unscored } = await db.from('hunter_leads').select('id', { count: 'exact', head: true })
      .eq('job_id', jobId).is('scored_at', null);
    if (job.status === 'failed' || (job.status === 'completed' && unscored)) {
      const hasLeads = job.leads_count > 0;
      const { error } = await db.from('hunter_jobs').update({
        status: hasLeads ? 'scoring' : 'pending',
        progress: hasLeads ? 25 : 5,
        // With companies in hand only the later steps are repeated; without any, search anew.
        ...(hasLeads
          ? { queries_done: job.search_plan.length }
          : { queries_done: 0, search_plan: [], queries_generated: [], known_skipped: 0 }),
        attempts: 0,
        started_at: new Date().toISOString(),
        completed_at: null, next_run_at: null, locked_until: null, error_message: null, state_code: null,
      }).eq('id', jobId).eq('status', job.status);
      if (error) return errorResponse(error.message, 500);
    } else if (job.status === 'completed') {
      return successResponse({ job_id: jobId, status: job.status, started: false });
    }

    inBackground(runNext(db, jobId));
    return successResponse({ job_id: jobId, started: true });
  } catch (err) {
    const e = toAppError(err);
    return errorResponse(e.message, e.statusCode);
  }
});
