"use client";

import { useState } from "react";

const field = "mt-1 w-full rounded-md border border-slate-300 px-3 py-2";

export function LoginForm() {
  const [notice, setNotice] = useState("");
  return (
    <form className="space-y-4 text-sm font-medium" onSubmit={(e) => { e.preventDefault(); setNotice("Sign-in is not built yet."); }}>
      <label className="block">Email<input type="email" autoComplete="username" required className={field} /></label>
      <label className="block">Password<input type="password" autoComplete="current-password" required className={field} /></label>
      <button type="submit" className="w-full rounded-md bg-slate-900 py-2.5 text-white">Sign in</button>
      <p role="status" className="text-xs text-amber-800">{notice}</p>
    </form>
  );
}
