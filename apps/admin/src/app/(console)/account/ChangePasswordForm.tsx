"use client";

import { type FormEvent, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { apiSend } from "@/lib/session";

const FIELDS = [
  { name: "currentPassword", label: "Current password", autoComplete: "current-password", min: 1 },
  { name: "newPassword", label: "New password (12 characters or more)", autoComplete: "new-password", min: 12 },
  { name: "repeat", label: "New password again", autoComplete: "new-password", min: 12 },
];

export function ChangePasswordForm() {
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    if (data.get("newPassword") !== data.get("repeat")) return setNotice("The two new passwords do not match.");
    setBusy(true);
    setNotice("");
    const result = await apiSend("POST", "/auth/change-password", {
      currentPassword: data.get("currentPassword"),
      newPassword: data.get("newPassword"),
    });
    if (!result.ok) {
      setBusy(false);
      return setNotice(result.message);
    }
    // A full load so every screen reads the new session.
    // eslint-disable-next-line @next/next/no-location-assign-relative-destination
    window.location.assign("/");
  }

  return (
    <form method="post" onSubmit={submit} className="max-w-md">
      <Card>
        <CardHeader>
          <h2 className="font-heading text-base leading-snug font-medium">Change password</h2>
        </CardHeader>
        <CardContent className="space-y-4">
          {FIELDS.map((f) => (
            <div key={f.name} className="space-y-1.5">
              <Label htmlFor={f.name}>{f.label}</Label>
              <Input id={f.name} name={f.name} type="password" autoComplete={f.autoComplete} minLength={f.min} required />
            </div>
          ))}
          <Button type="submit" disabled={busy}>{busy ? "Saving…" : "Change password"}</Button>
          <p role="alert" className="min-h-4 text-sm text-destructive">{notice}</p>
        </CardContent>
      </Card>
    </form>
  );
}
