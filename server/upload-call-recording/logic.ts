// Pure checks for upload-call-recording (WebCrypto and FormData only), so the
// same file runs in Deno on Supabase and in Node tests.

/** The handover's ledger mapping: these outcomes are not answered calls. */
export const ANSWERED_EXCLUDED = ['Not Answered', 'Busy', 'Switched Off', 'Wrong Number'];
/** ingest-call-recording accepts files up to 50 MB. */
export const MAX_BYTES = 50 * 1024 * 1024;
/** Same window as the call-server forwarder's retries. */
export const WINDOW_MS = 48 * 3600 * 1000;

export type AudioExt = 'm4a' | 'amr' | 'mp3' | 'ogg' | 'wav' | '3gp';
export type Refusal = { ok: false; status: number; reason: string };

const ascii = (b: Uint8Array, from: number, to: number) => String.fromCharCode(...b.subarray(from, to));

/** What the first bytes say the file is; null for anything that is not a call-recorder format. */
export function sniffAudio(b: Uint8Array): AudioExt | null {
  if (b.length < 12) {
    if (b.length >= 5 && ascii(b, 0, 5) === '#!AMR') return 'amr';
    return null;
  }
  if (ascii(b, 4, 8) === 'ftyp') {
    const brand = ascii(b, 8, 12);
    if (brand.startsWith('3gp') || brand.startsWith('3g2')) return '3gp';
    if (['M4A ', 'M4B ', 'mp42', 'mp41', 'dash'].includes(brand)) return 'm4a';
    return null; // e.g. isom/avc1 video
  }
  if (ascii(b, 0, 5) === '#!AMR') return 'amr';
  if (ascii(b, 0, 4) === 'OggS') return 'ogg';
  if (ascii(b, 0, 3) === 'ID3') return 'mp3';
  if (b[0] === 0xff && (b[1] & 0xe0) === 0xe0) return 'mp3';
  if (ascii(b, 0, 4) === 'RIFF' && ascii(b, 8, 12) === 'WAVE') return 'wav';
  return null;
}

export type Attempt = { staff_id: string; submitted_at: string | null; outcome: string | null } | null;

/** Only your own saved call from the last 48 hours; uploads only for answered calls. */
export function checkAttempt(a: Attempt, userId: string, now: Date, kind: 'upload' | 'skip' = 'upload'): { ok: true } | Refusal {
  if (!a) return { ok: false, status: 404, reason: 'not_found' };
  if (a.staff_id !== userId) return { ok: false, status: 403, reason: 'not_yours' };
  if (!a.submitted_at) return { ok: false, status: 404, reason: 'not_saved' };
  if (now.getTime() - new Date(a.submitted_at).getTime() > WINDOW_MS) return { ok: false, status: 410, reason: 'too_old' };
  if (kind === 'upload' && ANSWERED_EXCLUDED.includes(a.outcome ?? '')) return { ok: false, status: 410, reason: 'not_answered' };
  return { ok: true };
}

export async function sha256Hex(bytes: Uint8Array): Promise<string> {
  const d = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
  return [...d].map((x) => x.toString(16).padStart(2, '0')).join('');
}

/**
 * Checked before the body is read: a missing, malformed or too large
 * content-length is refused, so a chunked body cannot get past the limit.
 * (The app's multipart upload always declares its length.)
 */
export function checkContentLength(header: string | null): Refusal | null {
  if (header === null || !/^\d+$/.test(header.trim())) return { ok: false, status: 411, reason: 'length_required' };
  if (Number(header) > MAX_BYTES + 1024 * 1024) return { ok: false, status: 413, reason: 'too_large' };
  return null;
}

export type Upload = {
  callAttemptId: string;
  kind: 'upload' | 'skip';
  sha256?: string;
  durationSeconds?: number;
  file?: Blob;
  ext?: AudioExt;
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const HEX64 = /^[0-9a-f]{64}$/;

/** Reads and checks the phone's form. Hash and type are checked on the bytes actually received. */
export async function parseUpload(form: FormData): Promise<{ ok: true; value: Upload } | Refusal> {
  const callAttemptId = String(form.get('call_attempt_id') ?? '');
  if (!UUID.test(callAttemptId)) return { ok: false, status: 400, reason: 'bad_call_attempt_id' };
  const kind = form.get('kind');
  if (kind === 'skip') return { ok: true, value: { callAttemptId: callAttemptId.toLowerCase(), kind } };
  if (kind !== 'upload') return { ok: false, status: 400, reason: 'bad_kind' };

  const file = form.get('file');
  if (!(file instanceof Blob)) return { ok: false, status: 400, reason: 'no_file' };
  if (file.size > MAX_BYTES) return { ok: false, status: 413, reason: 'too_large' };
  const rawDuration = form.get('duration_seconds');
  let durationSeconds: number | undefined;
  if (rawDuration !== null && rawDuration !== '') {
    durationSeconds = Number(rawDuration);
    if (!Number.isInteger(durationSeconds) || durationSeconds < 0 || durationSeconds > 6 * 3600) {
      return { ok: false, status: 400, reason: 'bad_duration' };
    }
  }
  const bytes = new Uint8Array(await file.arrayBuffer());
  const ext = sniffAudio(bytes);
  if (!ext) return { ok: false, status: 400, reason: 'not_audio' };
  const sha256 = String(form.get('sha256') ?? '').toLowerCase();
  if (!HEX64.test(sha256) || sha256 !== (await sha256Hex(bytes))) return { ok: false, status: 400, reason: 'hash_mismatch' };
  return { ok: true, value: { callAttemptId: callAttemptId.toLowerCase(), kind, sha256, durationSeconds, file, ext } };
}

const MIME: Record<AudioExt, string> = {
  m4a: 'audio/mp4', amr: 'audio/amr', mp3: 'audio/mpeg', ogg: 'audio/ogg', wav: 'audio/wav', '3gp': 'audio/3gpp',
};

/** The same form the call-server forwarder sends to ingest-call-recording. */
export function ingestForm(u: Upload): FormData {
  const form = new FormData();
  form.set('call_attempt_id', u.callAttemptId);
  if (u.kind === 'skip' || !u.file || !u.sha256) {
    form.set('status', 'failed');
    form.set('provider_recording_id', `phone-skip:${u.callAttemptId}`);
    return form;
  }
  const ext = u.ext ?? 'ogg';
  form.set('status', 'available');
  // The same file for two calls gets the same id, which ingest refuses (409).
  form.set('provider_recording_id', `phone-sha256:${u.sha256}`);
  if (u.durationSeconds !== undefined) form.set('duration_seconds', String(u.durationSeconds));
  form.set('file', new Blob([u.file], { type: MIME[ext] }), `phone-${u.sha256}.${ext}`);
  return form;
}

/** What the phone is told after ingest answered. */
export function mapIngestStatus(status: number): number {
  if (status === 200 || status === 201) return 200;
  if (status === 409 || status === 404) return status;
  return 503;
}
