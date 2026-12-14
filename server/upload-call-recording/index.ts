// Supabase Edge Function: upload-call-recording
// A signed-in staff member uploads the phone's recording of their own saved,
// answered call. The file is checked here and handed to the existing
// ingest-call-recording with the server-side secret, exactly like the call
// server's forwarder does. The phone never sees that secret and never writes
// storage or tables. Logs carry no tokens, links, names or file contents.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { checkAttempt, checkContentLength, ingestForm, mapIngestStatus, parseUpload } from './logic.ts';

const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });

Deno.serve(async (req) => {
  // The app asks with OPTIONS whether this function is deployed (404 = not yet).
  if (req.method === 'OPTIONS') return new Response(null, { status: 204 });
  if (req.method !== 'POST') return json(405, { error: 'method_not_allowed' });

  const url = Deno.env.get('SUPABASE_URL');
  const anon = Deno.env.get('SUPABASE_ANON_KEY');
  const secret = Deno.env.get('RECORDING_INGEST_SECRET');
  if (!url || !anon || !secret) return json(503, { error: 'not_configured' });

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  if (!token) return json(401, { error: 'sign_in' });
  // Refuse undeclared or oversized bodies before reading them (form overhead allowed).
  const length = checkContentLength(req.headers.get('content-length'));
  if (length) return json(length.status, { error: length.reason });

  // A client acting AS the caller: row level security decides what they can read.
  const db = createClient(url, anon, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: who, error: authError } = await db.auth.getUser(token);
  if (authError || !who?.user) return json(401, { error: 'sign_in' });

  let form: FormData;
  try {
    form = await req.formData();
  } catch {
    return json(400, { error: 'bad_form' });
  }
  const parsed = await parseUpload(form);
  if (!parsed.ok) return json(parsed.status, { error: parsed.reason });
  const upload = parsed.value;

  const { data: attempt, error: readError } = await db
    .from('call_attempts')
    .select('staff_id, submitted_at, outcome')
    .eq('id', upload.callAttemptId)
    .maybeSingle();
  if (readError) return json(503, { error: 'lookup_failed' });
  const check = checkAttempt(attempt, who.user.id, new Date(), upload.kind);
  if (!check.ok) return json(check.status, { error: check.reason });

  let ingestStatus = 0;
  try {
    const res = await fetch(`${url}/functions/v1/ingest-call-recording`, {
      method: 'POST',
      headers: { 'x-recording-secret': secret },
      body: ingestForm(upload),
    });
    ingestStatus = res.status;
    await res.body?.cancel();
  } catch {
    ingestStatus = 0;
  }
  const status = mapIngestStatus(ingestStatus);
  console.log(JSON.stringify({ attempt: upload.callAttemptId, kind: upload.kind, bytes: upload.file?.size ?? 0, ingest: ingestStatus }));
  if (status === 200) return json(200, { status: upload.kind === 'skip' ? 'skipped' : 'uploaded' });
  return json(status, { error: status === 409 ? 'already_attached' : status === 404 ? 'not_saved' : 'ingest_unavailable' });
});
