// Browser side of sign-in. The tokens are HTTP-only cookies set by the API, so
// nothing here can read them.
export const API = process.env.NEXT_PUBLIC_API_URL ?? "http://localhost:4000";

export const authPost = (path: "login" | "refresh" | "logout", body?: object) =>
  fetch(`${API}/api/auth/${path}`, {
    method: "POST",
    credentials: "include",
    headers: body ? { "content-type": "application/json" } : undefined,
    body: body ? JSON.stringify(body) : undefined,
  });

/**
 * A refresh token works once, so tabs must take turns. The lock makes the second
 * tab wait and then send the cookie the first one received.
 */
export const refreshSession = async (): Promise<boolean> =>
  await navigator.locks.request("session-refresh", async () => (await authPost("refresh")).ok);

/** Only paths on this site, so a crafted link cannot send someone elsewhere. */
export function nextPath(): string {
  const next = new URLSearchParams(window.location.search).get("next") ?? "/";
  const url = new URL(next, window.location.origin);
  return url.origin === window.location.origin ? url.pathname + url.search : "/";
}

/** Sends a change to the API as the signed-in user, refreshing the session once if it has run out. */
export async function apiSend(
  method: "POST" | "PATCH" | "DELETE",
  path: string,
  body?: object,
): Promise<{ ok: boolean; message: string; data?: unknown }> {
  const send = () =>
    fetch(`${API}/api${path}`, {
      method,
      credentials: "include",
      headers: body ? { "content-type": "application/json" } : undefined,
      body: body ? JSON.stringify(body) : undefined,
    });
  try {
    let res = await send();
    if (res.status === 401 && (await refreshSession())) res = await send();
    if (res.ok) return { ok: true, message: "", data: await res.json().catch(() => null) };
    if (res.status === 401) return { ok: false, message: "Your session has ended. Reload the page to sign in again." };
    if (res.status === 429) return { ok: false, message: "Too many requests. Wait a minute and try again." };
    const data = (await res.json().catch(() => ({}))) as { message?: string | string[] };
    const message = Array.isArray(data.message) ? data.message.join(". ") : data.message;
    return { ok: false, message: res.status < 500 && message ? message : "Saving failed. Please try again." };
  } catch {
    return { ok: false, message: "The server cannot be reached. Please try again shortly." };
  }
}
