"use client";

import { type FormEvent, useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { authPost, nextPath, refreshSession } from "@/lib/session";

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
    <form method="post" className="space-y-4" onSubmit={signIn}>
      <div className="space-y-1.5">
        <Label htmlFor="email">Email</Label>
        <Input id="email" name="email" type="email" autoComplete="username" required />
      </div>
      <div className="space-y-1.5">
        <Label htmlFor="password">Password</Label>
        <Input id="password" name="password" type="password" autoComplete="current-password" required />
      </div>
      <Button type="submit" disabled={busy} className="w-full" size="lg">
        {busy ? "Signing in…" : "Sign in"}
      </Button>
      <p role="alert" className="min-h-4 text-sm text-destructive">{notice}</p>
    </form>
  );
}
