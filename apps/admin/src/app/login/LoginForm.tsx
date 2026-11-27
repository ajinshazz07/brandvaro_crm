"use client";

import { type FormEvent, useEffect, useState } from "react";
import { authPost, nextPath, refreshSession } from "@/lib/session";

const field = "mt-1 w-full rounded-md border border-slate-300 px-3 py-2";

export function LoginForm() {
  const [notice, setNotice] = useState("");
  const [busy, setBusy] = useState(false);

  // Someone sent here only because the short-lived token ran out goes straight back.
  useEffect(() => {
    refreshSession()
      .then((ok) => ok && window.location.replace(nextPath()))
      .catch(() => {});
  }, []);

  async function signIn(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    setBusy(true);
    setNotice("");
    try {
      const res = await authPost("login", { email: form.get("email"), password: form.get("password") });
      if (res.ok) return window.location.assign(nextPath());
      setNotice(
        res.status === 429 ? "Too many attempts. Wait a minute and try again."
        : res.status < 500 ? "Email or password is wrong."
        : "Sign-in failed. Please try again.",
      );
    } catch {
      setNotice("The server cannot be reached. Please try again shortly.");
    }
    setBusy(false);
  }

  return (
    <form method="post" className="space-y-4 text-sm font-medium" onSubmit={signIn}>
      <label className="block">Email<input name="email" type="email" autoComplete="username" required className={field} /></label>
      <label className="block">Password<input name="password" type="password" autoComplete="current-password" required className={field} /></label>
      <button type="submit" disabled={busy} className="w-full rounded-md bg-slate-900 py-2.5 text-white disabled:opacity-60">
        {busy ? "Signing in…" : "Sign in"}
      </button>
      <p role="alert" className="text-xs text-amber-800">{notice}</p>
    </form>
  );
}
