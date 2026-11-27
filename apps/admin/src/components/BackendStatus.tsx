import { connection } from "next/server";
import { cn } from "@/lib/utils";

const API_URL = process.env.API_URL ?? "http://localhost:4000";

async function check(): Promise<{ ok: boolean; text: string }> {
  try {
    const res = await fetch(`${API_URL}/api/health/ready`, { cache: "no-store", signal: AbortSignal.timeout(2000) });
    return res.ok ? { ok: true, text: "Connected" } : { ok: false, text: "Database unavailable" };
  } catch {
    return { ok: false, text: "Server unreachable" };
  }
}

/** Live check on every page load, so a connection problem is visible immediately. */
export async function BackendStatus() {
  await connection();
  const status = await check();
  return (
    <p role="status" className="flex items-center gap-2 text-xs text-muted-foreground">
      <span aria-hidden className={cn("size-2 shrink-0 rounded-full", status.ok ? "bg-emerald-500" : "bg-destructive")} />
      {status.text}
    </p>
  );
}
