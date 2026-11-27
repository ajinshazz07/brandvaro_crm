import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ActionButton, CreateForm, type Field } from "@/components/forms";
import { ErrorNotice, Loading, StatusBadge } from "@/components/ui";
import { apiGet, getMe, load } from "@/lib/api";
import type { ApiActivity, ApiBranch, ApiLeadDetail, ApiUser, Me } from "@/lib/api-types";
import { formatPhone, formatWhen } from "@/lib/format";

export const metadata: Metadata = { title: "Lead details" };

const text = (value: unknown) => (typeof value === "string" ? value : "");

function describe(a: ApiActivity, timeZone: string): React.ReactNode {
  const d = a.data ?? {};
  switch (a.type) {
    case "CREATED": return "Lead added";
    case "ASSIGNED": return `Assigned to ${text(d.assignee) || "nobody"} (${text(d.branch) || "needs routing"})`;
    case "CLAIMED": return "Taken";
    case "NOTE": return "Note";
    case "FOLLOW_UP": return `Follow-up set for ${d.dueAt ? formatWhen(text(d.dueAt), timeZone) : "later"}`;
    case "SOLD": return "Marked sold";
    case "LOST": return "Marked lost";
    case "REOPENED": return "Reopened";
    case "EDITED": return "Details edited";
    case "DELETED": return "Deleted";
    case "RESTORED": return "Restored";
    case "DUPLICATE": {
      const leads = Array.isArray(d.leads) ? (d.leads as { id: string; name: string }[]) : [];
      return (
        <>Same phone number as{" "}
          {leads.map((l, i) => <span key={l.id}>{i > 0 && ", "}<Link href={`/leads/${l.id}`} className="underline">{l.name}</Link></span>)}
        </>
      );
    }
    default: return a.type;
  }
}

async function assignFields(me: Me, lead: ApiLeadDetail): Promise<Field[]> {
  const scope = new URLSearchParams({ tenantId: lead.tenantId });
  const [{ branches }, { users }] = await Promise.all([
    apiGet<{ branches: ApiBranch[] }>(`/branches?${scope}`),
    apiGet<{ users: ApiUser[] }>(`/users?${scope}`),
  ]);
  const people = users.filter((u) => u.isActive && (u.role === "TELECALLER" || u.role === "MANAGER"));
  return [
    {
      name: "branchId",
      label: "Branch",
      defaultValue: lead.branchId ?? "",
      hint: me.role === "MANAGER" ? undefined : "Empty sends it back for routing",
      options: branches.filter((b) => b.isActive).map((b) => ({ value: b.id, label: b.name })),
    },
    {
      name: "assigneeId",
      label: "Assigned to",
      defaultValue: lead.assigneeId ?? "",
      options: people.map((u) => ({ value: u.id, label: `${u.name} (${u.branch?.name ?? "no branch"})` })),
    },
  ];
}

async function Details({ params }: { params: PageProps<"/leads/[id]">["params"] }) {
  const { id } = await params;
  const result = await load(Promise.all([getMe(), apiGet<{ lead: ApiLeadDetail }>(`/leads/${id}`)]));
  if (result.error) return <ErrorNotice error={result.error} />;
  const [me, { lead }] = result.data;

  const canManage = me.role !== "TELECALLER";
  const canWork = canManage || lead.assigneeId === me.id;
  const closed = lead.status === "SOLD" || lead.status === "LOST";
  const tz = lead.tenant.timeZone;
  const assign = canManage && !closed ? await load(assignFields(me, lead)) : null;

  const facts: [string, string][] = [
    ["Phone", formatPhone(lead.phone)],
    ["Email", lead.email ?? "—"],
    ["Source", lead.source === "META" ? "Meta" : "Manual"],
    ...(me.role === "SUPER_ADMIN" ? [["Client", lead.tenant.name] as [string, string]] : []),
    ["Branch", lead.branch?.name ?? "Needs routing"],
    ["Assigned to", lead.assignee?.name ?? "Unassigned"],
    ["Received", formatWhen(lead.createdAt, tz)],
    ["Next follow-up", lead.followUps[0] ? formatWhen(lead.followUps[0].dueAt, tz) : "—"],
  ];

  const outcomes = closed
    ? [{ value: "NOTE", label: "Note" }]
    : [
        { value: "NOTE", label: "Note" },
        { value: "FOLLOW_UP", label: "Follow up later" },
        { value: "SOLD", label: "Sold" },
        { value: "LOST", label: "Lost" },
      ];

  return (
    <>
      <div className="mb-6 flex flex-wrap items-center gap-3">
        <h1 className="text-2xl font-semibold">{lead.name}</h1>
        <StatusBadge status={lead.status} />
      </div>
      <div className="grid gap-6 md:grid-cols-2">
        <div className="space-y-6">
          <dl className="rounded-lg border border-border bg-card p-5 text-sm">
            {facts.map(([label, value]) => (
              <div key={label} className="flex justify-between gap-4 py-1.5">
                <dt className="text-muted-foreground">{label}</dt>
                <dd className="text-right font-medium">{value}</dd>
              </div>
            ))}
          </dl>

          {me.role === "TELECALLER" && !lead.assigneeId && (
            <div className="rounded-lg border border-border bg-card p-5">
              <p className="mb-3 text-sm text-muted-foreground">This lead is not assigned yet. Take it to start working on it.</p>
              <ActionButton path={`/leads/${lead.id}/claim`} label="Take this lead" />
            </div>
          )}

          {canWork && (me.role !== "TELECALLER" || lead.assigneeId === me.id) && (
            <CreateForm
              title={closed ? "Add a note" : "Record a call"}
              path={`/leads/${lead.id}/outcome`}
              submitLabel="Save"
              fields={[
                { name: "type", label: "Outcome", required: true, defaultValue: closed ? "NOTE" : undefined, options: outcomes },
                ...(closed ? [] : [{ name: "dueAt", label: "Follow up on", type: "datetime-local" as const, hint: "Only for Follow up later" }]),
                { name: "note", label: "Note", type: "textarea", hint: closed ? undefined : "Required for a note or a lost lead" },
              ]}
            />
          )}

          {assign?.error && <ErrorNotice error={assign.error} />}
          {assign?.data && <CreateForm title="Assign" path={`/leads/${lead.id}/assign`} submitLabel="Save assignment" fields={assign.data} />}

          {canWork && me.permissions.includes("lead.edit") && (
            <CreateForm
              title="Edit details"
              path={`/leads/${lead.id}`}
              method="PATCH"
              submitLabel="Save details"
              fields={[
                { name: "name", label: "Name", required: true, defaultValue: lead.name },
                { name: "phone", label: "Phone", required: true, defaultValue: formatPhone(lead.phone) },
                { name: "email", label: "Email", type: "email", defaultValue: lead.email ?? "" },
              ]}
            />
          )}

          {canManage && closed && (
            <div className="rounded-lg border border-border bg-card p-5">
              <p className="mb-3 text-sm text-muted-foreground">This lead is closed. Reopen it to work on it again.</p>
              <ActionButton path={`/leads/${lead.id}/reopen`} label="Reopen lead" confirmText={`Reopen ${lead.name}?`} />
            </div>
          )}
          {me.permissions.includes("lead.delete") && (
            <div className="rounded-lg border border-border bg-card p-5">
              <p className="mb-3 text-sm text-muted-foreground">Deleting hides this lead from everyone. It can be restored on request.</p>
              <ActionButton
                path={`/leads/${lead.id}`}
                method="DELETE"
                variant="destructive"
                label="Delete lead"
                confirmText={`Delete ${lead.name}? It will be hidden from everyone. It can be restored on request.`}
                redirectTo="/leads?deleted=1"
              />
            </div>
          )}
        </div>

        <section className="rounded-lg border border-border bg-card p-5">
          <h2 className="mb-3 text-sm font-semibold">Activity timeline</h2>
          <ol className="space-y-4 border-l border-border pl-4 text-sm">
            {lead.activities.map((a) => (
              <li key={a.id}>
                <p className="font-medium">{describe(a, tz)}</p>
                {a.note && <p className="mt-0.5 whitespace-pre-wrap text-foreground/80">{a.note}</p>}
                <p className="text-xs text-muted-foreground">{a.actor?.name ?? "System"} · {formatWhen(a.createdAt, tz)}</p>
              </li>
            ))}
          </ol>
        </section>
      </div>
    </>
  );
}

export default function LeadPage({ params }: PageProps<"/leads/[id]">) {
  return (
    <>
      <Link href="/leads" className="mb-4 inline-block text-sm text-muted-foreground hover:underline">← All leads</Link>
      <Suspense fallback={<Loading />}><Details params={params} /></Suspense>
    </>
  );
}
