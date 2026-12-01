// Auto Lead Pro — lead intake webhook (Meta lead ads via Pabbly Connect).
//
// POST https://<project>.supabase.co/functions/v1/intake?client_id=<uuid>
// Header: x-api-key: <client secret>   (or Authorization: Bearer <secret>)
// Body: JSON or form fields. Field names are flexible (see pick() below).
//
// Deploy:  supabase functions deploy intake --no-verify-jwt
// (Pabbly cannot send a Supabase JWT; the per-client secret is the auth.)
//
// Honest HTTP codes: 201 created, 200 existing/re-enquiry/test ignored,
// 400 bad payload, 401 bad secret, 403 inactive client, 500 our error
// (Pabbly retries on 5xx, so a lead is never silently lost).

import { createClient } from "jsr:@supabase/supabase-js@2";

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

type Body = Record<string, unknown>;

function reply(status: number, body: unknown) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

async function sha256Hex(text: string) {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// Constant-time compare so the secret can't be guessed by timing.
function safeEqual(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function redact(body: Body): Body {
  const out: Body = {};
  for (const [k, v] of Object.entries(body)) {
    out[k] = /secret|token|password|api[_-]?key|authorization/i.test(k) ? "[redacted]" : v;
  }
  return out;
}

async function readBody(req: Request): Promise<Body> {
  const type = req.headers.get("content-type") ?? "";
  if (type.includes("application/json")) return await req.json();
  if (type.includes("form")) return Object.fromEntries((await req.formData()).entries());
  const text = await req.text();
  try {
    return JSON.parse(text);
  } catch {
    return Object.fromEntries(new URLSearchParams(text));
  }
}

async function log(clientId: string | null, http: number, result: string, extra: Body = {}) {
  await supabase.from("intake_logs").insert({
    client_id: clientId,
    http_status: http,
    result,
    lead_id: extra.lead_id ?? null,
    error: extra.error ?? null,
    payload: extra.payload ?? null,
  });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return reply(405, { error: "Use POST" });

  const url = new URL(req.url);
  const clientId = url.searchParams.get("client_id");
  const secret =
    req.headers.get("x-api-key") ??
    req.headers.get("authorization")?.replace(/^Bearer\s+/i, "") ??
    url.searchParams.get("secret"); // legacy URLs; prefer the header

  // 1. Authenticate the client BEFORE reading the body.
  if (!clientId || !secret) {
    await log(clientId, 401, "rejected", { error: "Missing client_id or secret" });
    return reply(401, { error: "Missing client_id or secret" });
  }
  const { data: client, error: clientErr } = await supabase
    .from("clients")
    .select("id, status, webhook_secret_hash")
    .eq("id", clientId)
    .maybeSingle();
  if (clientErr) {
    await log(clientId, 500, "error", { error: clientErr.message });
    return reply(500, { error: "Server error, please retry" });
  }
  if (!client?.webhook_secret_hash || !safeEqual(client.webhook_secret_hash, await sha256Hex(secret))) {
    await log(clientId, 401, "rejected", { error: "Bad secret" });
    return reply(401, { error: "Invalid client or secret" });
  }
  if (client.status !== "active") {
    await log(clientId, 403, "rejected", { error: "Client inactive" });
    return reply(403, { error: "Client is not active" });
  }

  // 2. Read and clean the body.
  let body: Body;
  try {
    body = await readBody(req);
  } catch {
    await log(clientId, 400, "rejected", { error: "Unreadable body" });
    return reply(400, { error: "Could not read the request body" });
  }

  const pick = (...keys: string[]) => {
    for (const k of keys) {
      const v = body[k];
      if (v !== undefined && v !== null && String(v).trim() !== "") return String(v).trim();
    }
    return null;
  };

  const campaign = [pick("campaign_name", "campaign"), pick("form_name"), pick("ad_name")]
    .filter(Boolean)
    .join(" | ");

  const data = {
    name: pick("name", "full_name", "customer_name"),
    phone: pick("phone", "phone_number", "mobile", "mobile_number"),
    email: pick("email"),
    model: pick("model", "vehicle", "vehicle_model", "product"),
    source: pick("source") ?? "Meta",
    campaign: campaign || null,
    meta_lead_id: pick("meta_lead_id", "leadgen_id", "lead_id"),
    page_id: pick("page_id"),
    form_id: pick("form_id"),
    ad_id: pick("ad_id"),
    form_name: pick("form_name"),
    ad_name: pick("ad_name"),
    branch_code: pick("branch_code"),
    branch: pick("branch", "branch_name", "showroom"),
    city: pick("city"),
    remarks: pick("remarks", "message", "comments"),
    raw: redact(body),
  };

  // 3. One intake path in the database.
  const { data: result, error } = await supabase.rpc("intake_lead", {
    p_client: client.id,
    p_data: data,
    p_actor: null,
  });

  if (error) {
    await log(clientId, 500, "error", { error: error.message, payload: data.raw });
    return reply(500, { error: "Server error, please retry" });
  }

  const http = Number(result?.http ?? 500);
  await log(clientId, http, String(result?.status ?? "unknown"), {
    lead_id: result?.lead_id,
    error: result?.error,
    payload: data.raw,
  });
  return reply(http, result);
});
