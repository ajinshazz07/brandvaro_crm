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
