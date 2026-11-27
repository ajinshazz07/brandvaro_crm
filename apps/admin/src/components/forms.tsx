"use client";

import { useRouter } from "next/navigation";
import { type FormEvent, useState } from "react";
import { apiSend } from "@/lib/session";

export type Field = {
  name: string;
  label: string;
  type?: "text" | "email" | "password";
  required?: boolean;
  minLength?: number;
  defaultValue?: string;
  hint?: string;
  options?: { value: string; label: string }[];
};

const input = "mt-1 w-full rounded-md border border-slate-300 bg-white px-3 py-2 text-sm font-normal";

/** Posts the fields to the API, then reloads the page's data. Empty fields are left out. */
export function CreateForm({ title, path, fields, submitLabel }: { title: string; path: string; fields: Field[]; submitLabel: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<{ ok: boolean; text: string } | null>(null);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const body = Object.fromEntries([...new FormData(form)].filter(([, value]) => value !== ""));
    setBusy(true);
    setNotice(null);
    const result = await apiSend("POST", path, body);
    setBusy(false);
    if (!result.ok) return setNotice({ ok: false, text: result.message });
    form.reset();
    setNotice({ ok: true, text: "Saved." });
    router.refresh();
  }

  return (
    <form onSubmit={submit} className="rounded-lg border border-slate-200 bg-white p-5">
      <h2 className="mb-4 font-semibold">{title}</h2>
      <div className="grid gap-4 sm:grid-cols-2">
        {fields.map((f) => (
          <label key={f.name} className="block text-sm font-medium">
            {f.label}
            {f.options ? (
              <select name={f.name} required={f.required} defaultValue={f.defaultValue ?? ""} className={input}>
                <option value="" disabled={f.required}>{f.required ? "Choose…" : "None"}</option>
                {f.options.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
              </select>
            ) : (
              <input
                name={f.name}
                type={f.type ?? "text"}
                required={f.required}
                minLength={f.minLength}
                defaultValue={f.defaultValue}
                autoComplete={f.type === "password" ? "new-password" : "off"}
                className={input}
              />
            )}
            {f.hint && <span className="mt-1 block text-xs font-normal text-slate-500">{f.hint}</span>}
          </label>
        ))}
      </div>
      <div className="mt-4 flex flex-wrap items-center gap-3">
        <button type="submit" disabled={busy} className="rounded-md bg-slate-900 px-4 py-2 text-sm font-medium text-white disabled:opacity-60">
          {busy ? "Saving…" : submitLabel}
        </button>
        <p role="status" className={`text-sm ${notice?.ok ? "text-emerald-700" : "text-red-700"}`}>{notice?.text}</p>
      </div>
    </form>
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
    <button type="button" onClick={toggle} disabled={busy} className="text-sm text-slate-600 underline hover:text-slate-900 disabled:opacity-60">
      {active ? "Deactivate" : "Activate"}
    </button>
  );
}
