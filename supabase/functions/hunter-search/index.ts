// Starts a search. hunter-extract does the work; the app follows the job row.
import { handleCors, successResponse, errorResponse } from '../_shared/cors.ts';
import { validateRequired, validateStringArray, validateOptionalString, toAppError } from '../_shared/core.ts';
import { inBackground, requireEditor, serviceClient } from '../_shared/auth.ts';

const MAX_ACTIVE = 3;
const CUSTOMER_TYPES = ['importer', 'retailer', 'contractor', 'end_user'];

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;
  try {
    const userId = await requireEditor(req);
    if (userId instanceof Response) return userId;

    const body = await req.json().catch(() => null);
    if (!body || typeof body !== 'object') return errorResponse('Invalid JSON body', 400);
    const products = validateStringArray(body.products, 'products', 20, 100);
    const countries = validateStringArray(body.target_countries, 'target_countries', 20, 100);
    if (products.length === 0) return errorResponse('At least one product is required', 400);
    if (countries.length === 0) return errorResponse('At least one target country is required', 400);
    const language = validateOptionalString(body.language, 'language', 10) ?? 'en';

    // Search and AI credit is shared by the company, so one user cannot use it all in a day.
    const db = serviceClient();
    const dailyLimit = Number(Deno.env.get('HUNTER_DAILY_LIMIT') ?? 20);
    const since = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
    const { data: recent, error: countError } = await db.from('hunter_jobs')
      .select('status').eq('user_id', userId).gte('created_at', since).limit(1000);
    if (countError) return errorResponse(countError.message, 500);
    if (recent.length >= dailyLimit) return errorResponse('Daily search limit reached', 429, 'daily_limit');
    if (recent.filter((j) => !['completed', 'failed'].includes(j.status)).length >= MAX_ACTIVE) {
      return errorResponse('Wait for the running searches to finish', 429, 'too_many_active');
    }

    const { data: job, error } = await db.from('hunter_jobs').insert({
      user_id: userId,
      industry: validateRequired(body.industry, 'industry', 3).slice(0, 200),
      products,
      target_countries: countries,
      customer_types: validateStringArray(body.customer_types, 'customer_types', 10, 30).filter((t) => CUSTOMER_TYPES.includes(t)),
      notes: validateOptionalString(body.notes, 'notes', 1000),
      language: ['ar', 'en', 'zh'].includes(language) ? language : 'en',
      progress: 5,
      started_at: new Date().toISOString(),
    }).select('id, status').single();
    if (error) return errorResponse(`Failed to create job: ${error.message}`, 500);

    // If this call is lost, the database wakes the worker within a minute.
    inBackground(fetch(`${Deno.env.get('SUPABASE_URL')}/functions/v1/hunter-extract`, {
      method: 'POST',
      headers: { Authorization: req.headers.get('Authorization')!, 'Content-Type': 'application/json' },
      body: JSON.stringify({ job_id: job.id }),
    }));
    return successResponse({ job_id: job.id, status: job.status });
  } catch (err) {
    const e = toAppError(err);
    return errorResponse(e.message, e.statusCode);
  }
});
