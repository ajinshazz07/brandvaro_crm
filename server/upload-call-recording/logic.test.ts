// Run: node --test server/upload-call-recording/logic.test.ts   (Node 24, no build step)
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  ANSWERED_EXCLUDED, MAX_BYTES, WINDOW_MS, checkAttempt, checkContentLength, ingestForm, mapIngestStatus, parseUpload, sha256Hex, sniffAudio,
} from './logic.ts';

const bytes = (...parts: (string | number[])[]) =>
  Uint8Array.from(parts.flatMap((p) => (typeof p === 'string' ? [...p].map((c) => c.charCodeAt(0)) : p)));

test('sniffAudio knows the call recorder formats', () => {
  assert.equal(sniffAudio(bytes([0, 0, 0, 0x20], 'ftypM4A ', [0, 0, 0, 0])), 'm4a');
  assert.equal(sniffAudio(bytes([0, 0, 0, 0x18], 'ftyp3gp4', [0, 0, 0, 0])), '3gp');
  assert.equal(sniffAudio(bytes([0, 0, 0, 0x18], 'ftypmp42', [0, 0, 0, 0])), 'm4a');
  assert.equal(sniffAudio(bytes('#!AMR\n', [0, 0, 0, 0, 0, 0])), 'amr');
  assert.equal(sniffAudio(bytes('OggS', [0, 2, 0, 0, 0, 0, 0, 0])), 'ogg');
  assert.equal(sniffAudio(bytes('ID3', [3, 0, 0, 0, 0, 0, 0, 0, 0])), 'mp3');
  assert.equal(sniffAudio(bytes([0xff, 0xfb, 0x90, 0x64, 0, 0, 0, 0, 0, 0, 0, 0])), 'mp3');
  assert.equal(sniffAudio(bytes('RIFF', [0, 0, 0, 0], 'WAVE', [0, 0, 0, 0])), 'wav');
});

test('sniffAudio refuses other files', () => {
  assert.equal(sniffAudio(bytes([0x89], 'PNG', [0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0])), null);
  assert.equal(sniffAudio(bytes('%PDF-1.7', [0, 0, 0, 0])), null);
  assert.equal(sniffAudio(new Uint8Array()), null);
  assert.equal(sniffAudio(bytes([0, 0, 0, 0x20], 'ftypisom', [0, 0, 0, 0])), null, 'mp4 video is not a call recording');
});

const now = new Date('2026-12-15T10:00:00Z');
const mine = { staff_id: 'u1', submitted_at: '2026-12-15T09:00:00Z', outcome: 'Interested' };

test('checkAttempt: only your own saved, answered call from the last 48 hours', () => {
  assert.deepEqual(checkAttempt(mine, 'u1', now), { ok: true });
  assert.deepEqual(checkAttempt(null, 'u1', now), { ok: false, status: 404, reason: 'not_found' });
  assert.deepEqual(checkAttempt(mine, 'u2', now), { ok: false, status: 403, reason: 'not_yours' });
  assert.deepEqual(checkAttempt({ ...mine, submitted_at: null }, 'u1', now), { ok: false, status: 404, reason: 'not_saved' });
  const old = new Date(now.getTime() - 49 * 3600 * 1000).toISOString();
  assert.deepEqual(checkAttempt({ ...mine, submitted_at: old }, 'u1', now), { ok: false, status: 410, reason: 'too_old' });
  for (const outcome of ANSWERED_EXCLUDED) {
    assert.deepEqual(checkAttempt({ ...mine, outcome }, 'u1', now), { ok: false, status: 410, reason: 'not_answered' });
  }
  assert.equal(WINDOW_MS, 48 * 3600 * 1000);
});

test('checkAttempt: skipping is allowed for any saved call of yours', () => {
  assert.deepEqual(checkAttempt({ ...mine, outcome: 'Busy' }, 'u1', now, 'skip'), { ok: true });
});

test('ingestForm: what the existing ingest-call-recording expects', async () => {
  const file = new Blob([bytes('OggS', [0, 0, 0, 0])], { type: 'audio/ogg' });
  const f = ingestForm({ callAttemptId: 'a1', kind: 'upload', sha256: 'abc', durationSeconds: 42, file, ext: 'ogg' });
  assert.equal(f.get('call_attempt_id'), 'a1');
  assert.equal(f.get('status'), 'available');
  assert.equal(f.get('provider_recording_id'), 'phone-sha256:abc');
  assert.equal(f.get('duration_seconds'), '42');
  const sent = f.get('file') as File;
  assert.equal(sent.name, 'phone-abc.ogg');
  assert.equal(sent.size, 8);

  const skip = ingestForm({ callAttemptId: 'a1', kind: 'skip' });
  assert.equal(skip.get('status'), 'failed');
  assert.equal(skip.get('file'), null);
  assert.equal(skip.get('provider_recording_id'), 'phone-skip:a1');
});

test('mapIngestStatus', () => {
  assert.equal(mapIngestStatus(200), 200);
  assert.equal(mapIngestStatus(201), 200);
  assert.equal(mapIngestStatus(409), 409);
  assert.equal(mapIngestStatus(404), 404);
  assert.equal(mapIngestStatus(500), 503);
  assert.equal(mapIngestStatus(401), 503, 'a wrong server secret is a server fault, not the phone user');
});

const id = '0b6f6a0e-3c1e-4d55-9a7a-2b8f4c1d9e10';
const audio = bytes('OggS', [0, 2, 0, 0, 0, 0, 0, 0, 1, 2, 3, 4]);

test('parseUpload accepts a valid upload and checks the hash', async () => {
  const form = new FormData();
  form.set('call_attempt_id', id);
  form.set('kind', 'upload');
  form.set('sha256', await sha256Hex(audio));
  form.set('duration_seconds', '61');
  form.set('file', new Blob([audio]), 'x.ogg');
  const r = await parseUpload(form);
  assert.equal(r.ok, true);
  if (r.ok) {
    assert.equal(r.value.ext, 'ogg');
    assert.equal(r.value.durationSeconds, 61);
  }
});

test('parseUpload refusals', async () => {
  const base = async (edit: (f: FormData) => void | Promise<void>) => {
    const f = new FormData();
    f.set('call_attempt_id', id);
    f.set('kind', 'upload');
    f.set('sha256', await sha256Hex(audio));
    f.set('file', new Blob([audio]), 'x.ogg');
    await edit(f);
    return parseUpload(f);
  };
  assert.deepEqual(await base((f) => f.set('call_attempt_id', 'nope')), { ok: false, status: 400, reason: 'bad_call_attempt_id' });
  assert.deepEqual(await base((f) => f.set('kind', 'other')), { ok: false, status: 400, reason: 'bad_kind' });
  assert.deepEqual(await base((f) => f.delete('file')), { ok: false, status: 400, reason: 'no_file' });
  assert.deepEqual(await base((f) => f.set('sha256', 'a'.repeat(64))), { ok: false, status: 400, reason: 'hash_mismatch' });
  assert.deepEqual(await base((f) => f.set('file', new Blob([bytes('%PDF-1.7', [0, 0, 0, 0])]), 'x.ogg')),
    { ok: false, status: 400, reason: 'not_audio' });
  const big = new Uint8Array(MAX_BYTES + 1);
  big.set(audio);
  assert.deepEqual(await base((f) => f.set('file', new Blob([big]), 'x.ogg')), { ok: false, status: 413, reason: 'too_large' });
  assert.deepEqual(await base((f) => f.set('duration_seconds', '-3')), { ok: false, status: 400, reason: 'bad_duration' });
});

test('parseUpload: a skip needs no file', async () => {
  const f = new FormData();
  f.set('call_attempt_id', id);
  f.set('kind', 'skip');
  const r = await parseUpload(f);
  assert.equal(r.ok, true);
});

test('checkContentLength: the body size must be declared and within the limit before reading', () => {
  assert.deepEqual(checkContentLength(null), { ok: false, status: 411, reason: 'length_required' });
  assert.deepEqual(checkContentLength('abc'), { ok: false, status: 411, reason: 'length_required' });
  assert.deepEqual(checkContentLength('-5'), { ok: false, status: 411, reason: 'length_required' });
  assert.deepEqual(checkContentLength(String(MAX_BYTES + 2 * 1024 * 1024)), { ok: false, status: 413, reason: 'too_large' });
  assert.equal(checkContentLength('2048'), null);
  assert.equal(checkContentLength(String(MAX_BYTES + 1024)), null, 'form overhead allowed');
});
