import Link from "next/link";
import type { ReactNode } from "react";
import { type ApiLead, type LeadStatus, STATUS_LABEL } from "@/lib/api-types";
import { formatPhone, formatWhen } from "@/lib/format";

export function PageTitle({ title, text }: { title: string; text: string }) {
  return (
    <header className="mb-6">
      <h1 className="text-2xl font-semibold tracking-tight">{title}</h1>
      <p className="mt-1 text-sm text-slate-600">{text}</p>
    </header>
  );
}

/** Marks a screen that still shows made-up data. */
export const SampleNotice = () => (
  <p className="mb-6 rounded-lg border border-amber-200 bg-amber-50 px-4 py-2 text-sm text-amber-900">
    Sample data only. Nothing on this screen is saved or comes from the database yet.
  </p>
);

export const Empty = ({ text }: { text: string }) => (
  <p className="rounded-lg border border-slate-200 bg-white p-8 text-center text-sm text-slate-500">{text}</p>
);

export const ErrorNotice = ({ error }: { error: { message: string } }) => (
  <p role="alert" className="rounded-lg border border-red-200 bg-red-50 p-4 text-sm text-red-800">{error.message}</p>
);

export const ActiveBadge = ({ active }: { active: boolean }) => (
  <span className={`rounded-full px-2.5 py-0.5 text-xs font-medium ${active ? "bg-emerald-100 text-emerald-900" : "bg-slate-200 text-slate-700"}`}>
    {active ? "Active" : "Inactive"}
  </span>
);

export const Loading = () => <div aria-busy="true" aria-label="Loading" className="h-48 animate-pulse rounded-lg bg-slate-200/70" />;

const statusStyle: Record<LeadStatus, string> = {
  NEW: "bg-sky-100 text-sky-900",
  ASSIGNED: "bg-indigo-100 text-indigo-900",
  FOLLOW_UP: "bg-amber-100 text-amber-900",
  SOLD: "bg-emerald-100 text-emerald-900",
  LOST: "bg-slate-200 text-slate-700",
};

export function StatusBadge({ status }: { status: LeadStatus }) {
  return <span className={`rounded-full px-2.5 py-0.5 text-xs font-medium whitespace-nowrap ${statusStyle[status]}`}>{STATUS_LABEL[status]}</span>;
}

export function Table({ head, children }: { head: string[]; children: ReactNode }) {
  return (
    <div className="overflow-x-auto rounded-lg border border-slate-200 bg-white">
      <table className="w-full min-w-[560px] text-left text-sm [&_td]:px-4 [&_td]:py-3">
        <thead className="border-b border-slate-200 bg-slate-50 text-xs text-slate-500 uppercase">
          <tr>{head.map((h, i) => <th key={`${h}-${i}`} className="px-4 py-3 font-medium">{h}</th>)}</tr>
        </thead>
        <tbody className="divide-y divide-slate-100">{children}</tbody>
      </table>
    </div>
  );
}

export function LeadTable({ leads, showClient = false, empty = "No leads here." }: { leads: ApiLead[]; showClient?: boolean; empty?: string }) {
  if (leads.length === 0) return <Empty text={empty} />;
  return (
    <Table head={["Lead", "Phone", "Branch", "Assigned to", "Status", "Follow-up"]}>
      {leads.map((l) => (
        <tr key={l.id} className="hover:bg-slate-50">
          <td>
            <Link href={`/leads/${l.id}`} className="font-medium hover:underline">{l.name}</Link>
            <div className="text-xs text-slate-500">{l.source === "META" ? "Meta" : "Manual"}{showClient ? ` · ${l.tenant.name}` : ""}</div>
          </td>
          <td className="whitespace-nowrap tabular-nums">{formatPhone(l.phone)}</td>
          <td>{l.branch?.name ?? <span className="text-amber-800">Needs routing</span>}</td>
          <td>{l.assignee?.name ?? "Unassigned"}</td>
          <td><StatusBadge status={l.status} /></td>
          <td className="whitespace-nowrap">{l.followUps[0] ? formatWhen(l.followUps[0].dueAt, l.tenant.timeZone) : "—"}</td>
        </tr>
      ))}
    </Table>
  );
}
