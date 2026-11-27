"use client";

import { useRouter } from "next/navigation";
import { type FormEvent, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";
import { apiSend } from "@/lib/session";
import { cn } from "@/lib/utils";

export type Field = {
  name: string;
  label: string;
  /** datetime-local values are sent with the browser's time zone. */
  type?: "text" | "email" | "password" | "datetime-local" | "textarea";
  /** Overrides the browser autofill hint, e.g. "current-password". */
  autoComplete?: string;
  required?: boolean;
  minLength?: number;
  defaultValue?: string;
  hint?: string;
  options?: { value: string; label: string }[];
};

const fieldClass = "mt-1.5 w-full";

type FormProps = {
  title: string;
  path: string;
  fields: Field[];
  submitLabel: string;
  /** Opens the created record, e.g. { key: "lead", href: "/leads/" }. */
  openCreated?: { key: string; href: string };
  /** PATCH edits an existing record and keeps the values shown after saving. */
  method?: "POST" | "PATCH";
};

/** Posts the fields to the API, then reloads the page's data. Empty fields are left out. */
export function CreateForm({ title, path, fields, submitLabel, openCreated, method = "POST" }: FormProps) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<{ ok: boolean; text: string } | null>(null);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const dates = new Set(fields.filter((f) => f.type === "datetime-local").map((f) => f.name));
    const body = Object.fromEntries(
      [...new FormData(form)]
        .filter(([, value]) => value !== "")
        .map(([name, value]) => [name, dates.has(name) ? new Date(String(value)).toISOString() : value]),
    );
    setBusy(true);
    setNotice(null);
    const result = await apiSend(method, path, body);
    setBusy(false);
    if (!result.ok) return setNotice({ ok: false, text: result.message });
    const created = openCreated && (result.data as Record<string, { id?: string }> | null)?.[openCreated.key]?.id;
    if (created) return router.push(openCreated.href + created);
    if (method === "POST") form.reset();
    setNotice({ ok: true, text: "Saved." });
    router.refresh();
  }

  return (
    <form onSubmit={submit}>
      <Card>
        <CardHeader>
          <h2 className="font-heading text-base leading-snug font-medium">{title}</h2>
        </CardHeader>
        <CardContent>
          <div className="grid gap-4 sm:grid-cols-2">
            {fields.map((f) => {
              const id = `${path}-${f.name}`;
              return (
                <div key={f.name} className={cn(f.type === "textarea" && "sm:col-span-2")}>
                  <Label htmlFor={id}>{f.label}</Label>
                  {f.options ? (
                    <NativeSelect id={id} name={f.name} required={f.required} defaultValue={f.defaultValue ?? ""} className={fieldClass}>
                      <NativeSelectOption value="" disabled={f.required}>{f.required ? "Choose…" : "None"}</NativeSelectOption>
                      {f.options.map((o) => <NativeSelectOption key={o.value} value={o.value}>{o.label}</NativeSelectOption>)}
                    </NativeSelect>
                  ) : f.type === "textarea" ? (
                    <Textarea id={id} name={f.name} required={f.required} defaultValue={f.defaultValue} rows={3} className={fieldClass} />
                  ) : (
                    <Input
                      id={id}
                      name={f.name}
                      type={f.type ?? "text"}
                      required={f.required}
                      minLength={f.minLength}
                      defaultValue={f.defaultValue}
                      autoComplete={f.autoComplete ?? (f.type === "password" ? "new-password" : "off")}
                      className={fieldClass}
                    />
                  )}
                  {f.hint && <p className="mt-1.5 text-xs text-muted-foreground">{f.hint}</p>}
                </div>
              );
            })}
          </div>
          <div className="mt-5 flex flex-wrap items-center gap-3">
            <Button type="submit" disabled={busy}>{busy ? "Saving…" : submitLabel}</Button>
            <p role="status" className={cn("text-sm", notice?.ok ? "text-emerald-700" : "text-destructive")}>{notice?.text}</p>
          </div>
        </CardContent>
      </Card>
    </form>
  );
}

type ActionProps = {
  path: string;
  label: string;
  confirmText?: string;
  method?: "POST" | "DELETE";
  variant?: "default" | "destructive";
  /** Where to go afterwards; otherwise the page reloads its data. */
  redirectTo?: string;
};

/** A button that sends one request to the API, e.g. to claim, reopen or delete a lead. */
export function ActionButton({ path, label, confirmText, method = "POST", variant = "default", redirectTo }: ActionProps) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function run() {
    if (confirmText && !window.confirm(confirmText)) return;
    setBusy(true);
    const result = await apiSend(method, path, method === "POST" ? {} : undefined);
    setBusy(false);
    if (!result.ok) return window.alert(result.message);
    if (redirectTo) router.push(redirectTo);
    else router.refresh();
  }

  return (
    <Button type="button" variant={variant} onClick={run} disabled={busy}>
      {busy ? "Working…" : label}
    </Button>
  );
}

/** Renames a record with a single prompt. */
export function RenameButton({ path, name }: { path: string; name: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function rename() {
    const next = window.prompt("New name", name)?.trim();
    if (!next || next === name) return;
    setBusy(true);
    const result = await apiSend("PATCH", path, { name: next });
    setBusy(false);
    if (result.ok) router.refresh();
    else window.alert(result.message);
  }

  return (
    <Button type="button" variant="ghost" size="sm" onClick={rename} disabled={busy}>
      Rename
    </Button>
  );
}

export function ActiveToggle({ path, active, name, warning }: { path: string; active: boolean; name: string; warning?: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function toggle() {
    if (active && !window.confirm(`Deactivate ${name}?${warning ? `\n\n${warning}` : ""}`)) return;
    setBusy(true);
    const result = await apiSend("PATCH", path, { isActive: !active });
    setBusy(false);
    if (result.ok) router.refresh();
    else window.alert(result.message);
  }

  return (
    <Button type="button" variant="outline" size="sm" onClick={toggle} disabled={busy}>
      {active ? "Deactivate" : "Activate"}
    </Button>
  );
}
