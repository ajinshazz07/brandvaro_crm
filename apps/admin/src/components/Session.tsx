"use client";

import { LogOut } from "lucide-react";
import { useEffect } from "react";
import { Button } from "@/components/ui/button";
import { authPost, refreshSession } from "@/lib/session";

/** Keeps the 15-minute access token fresh while the console is open, and signs out. */
export function Session() {
  useEffect(() => {
    const timer = setInterval(() => void refreshSession().catch(() => {}), 10 * 60_000);
    return () => clearInterval(timer);
  }, []);

  async function signOut() {
    try {
      const res = await authPost("logout");
      if (!res.ok) throw new Error();
      // A full load on purpose: nothing from the signed-in session stays in memory.
      // eslint-disable-next-line @next/next/no-location-assign-relative-destination
      window.location.assign("/login");
    } catch {
      window.alert("Sign-out failed. Check your connection and try again.");
    }
  }

  return (
    <Button variant="ghost" size="sm" onClick={signOut} className="justify-start px-2 text-muted-foreground">
      <LogOut /> Sign out
    </Button>
  );
}
