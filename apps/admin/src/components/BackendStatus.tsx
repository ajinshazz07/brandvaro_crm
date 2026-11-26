import { connection } from "next/server";

const API_URL = process.env.API_URL ?? "http://localhost:4000";

async function check(): Promise<{ ok: boolean; text: string }> {
  try {
    const res = await fetch(`${API_URL}/api/health/ready`, { cache: "no-store", signal: AbortSignal.timeout(2000) });
    return res.ok
      ? { ok: true, text: "API and database connected" }
      : { ok: false, text: "API running, database down. Run: docker compose up -d" };
  } catch {
    return { ok: false, text: "API not reachable. Run: npm run dev (from the project root)" };
  }
}

/** Live check on every page load, so a local setup problem is visible immediately. */
export async function BackendStatus() {
  await connection();
  const status = await check();
  return (
    <p role="status" className="flex items-start gap-2 text-xs text-slate-600">
      <span aria-hidden className={`mt-1 h-2 w-2 shrink-0 rounded-full ${status.ok ? "bg-emerald-500" : "bg-red-500"}`} />
      {status.text}
    </p>
  );
}
