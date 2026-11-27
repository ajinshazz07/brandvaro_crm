// Server side: reads from the API as the signed-in user. Server components only.
import { cookies } from "next/headers";
import { cache } from "react";
import type { Me } from "./api-types";

const API_URL = process.env.API_URL ?? "http://localhost:4000";

const MESSAGES: Record<number, string> = {
  401: "Your session has ended. Reload the page to sign in again.",
  403: "Your role does not allow you to see this.",
  404: "Not found.",
  429: "Too many requests. Wait a minute and reload.",
  503: "The server cannot be reached. Please try again shortly.",
};

export class ApiError extends Error {
  constructor(readonly status: number) {
    super(MESSAGES[status] ?? "Something went wrong loading this. Please reload.");
  }
}

export async function apiGet<T>(path: string): Promise<T> {
  const token = (await cookies()).get("access_token")?.value;
  let res: Response;
  try {
    res = await fetch(`${API_URL}/api${path}`, {
      headers: token ? { cookie: `access_token=${token}` } : {},
      cache: "no-store",
      signal: AbortSignal.timeout(5000),
    });
  } catch {
    throw new ApiError(503);
  }
  if (!res.ok) throw new ApiError(res.status);
  return (await res.json()) as T;
}

/** Turns an API failure into a value, so a page can show it instead of crashing. */
export async function load<T>(promise: Promise<T>): Promise<{ data: T; error?: never } | { data?: never; error: ApiError }> {
  try {
    return { data: await promise };
  } catch (error) {
    if (error instanceof ApiError) return { error };
    throw error;
  }
}

/** Once per request, however many components ask. */
export const getMe = cache(async () => (await apiGet<{ user: Me }>("/auth/me")).user);
