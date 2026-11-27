import { type NextRequest, NextResponse } from "next/server";

const API_URL = process.env.API_URL ?? "http://localhost:4000";

/**
 * No console page is served without a session the API accepts. This guards the
 * screens; the API still checks every request for data.
 */
export async function proxy(request: NextRequest) {
  const token = request.cookies.get("access_token")?.value;
  if (token) {
    try {
      const res = await fetch(`${API_URL}/api/auth/me`, {
        headers: { cookie: `access_token=${token}` },
        cache: "no-store",
        signal: AbortSignal.timeout(5000),
      });
      if (res.ok) {
        const { user } = (await res.json()) as { user: { mustChangePassword: boolean } };
        // With a temporary password, the account screen is the only screen.
        if (user.mustChangePassword && request.nextUrl.pathname !== "/account") {
          return NextResponse.redirect(new URL("/account", request.url));
        }
        return NextResponse.next();
      }
      if (res.status !== 401) return unavailable();
    } catch {
      return unavailable();
    }
  }
  const login = new URL("/login", request.url);
  login.searchParams.set("next", request.nextUrl.pathname + request.nextUrl.search);
  return NextResponse.redirect(login);
}

const unavailable = () =>
  new NextResponse("The server cannot be reached. Please try again shortly.", { status: 503 });

export const config = { matcher: ["/((?!login|_next/static|_next/image|favicon.ico).*)"] };
