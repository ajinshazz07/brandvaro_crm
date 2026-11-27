import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { CreateForm, type Field } from "@/components/forms";
import { ErrorNotice, LeadTable, Loading, PageTitle } from "@/components/ui";
import { apiGet, getMe, load } from "@/lib/api";
import { type ApiBranch, type ApiTenant, type LeadPage, type Me, viewsFor } from "@/lib/api-types";

export const metadata: Metadata = { title: "Leads" };

type Search = PageProps<"/leads">["searchParams"];
const one = (value: string | string[] | undefined) => (Array.isArray(value) ? value[0] : value) ?? "";

function href(view: string, q: string, page = 1) {
  const params = new URLSearchParams();
  if (view !== "all") params.set("view", view);
  if (q) params.set("q", q);
  if (page > 1) params.set("page", String(page));
  const query = params.toString();
  return query ? `/leads?${query}` : "/leads";
}

async function addLeadFields(me: Me): Promise<Field[]> {
  const isSuper = me.role === "SUPER_ADMIN";
  const isAdmin = isSuper || me.role === "CLIENT_ADMIN";
  const [tenants, branches] = await Promise.all([
    isSuper ? apiGet<{ tenants: ApiTenant[] }>("/tenants").then((r) => r.tenants) : [],
    isAdmin ? apiGet<{ branches: ApiBranch[] }>("/branches").then((r) => r.branches) : [],
  ]);
  return [
    ...(isSuper ? [{ name: "tenantId", label: "Client", required: true, options: tenants.filter((t) => t.isActive).map((t) => ({ value: t.id, label: t.name })) }] : []),
    ...(isAdmin
      ? [{
          name: "branchId",
          label: "Branch",
          hint: "Leave empty to route it later",
          options: branches.filter((b) => b.isActive).map((b) => ({ value: b.id, label: isSuper ? `${b.tenant.name} · ${b.name}` : b.name })),
        }]
      : []),
    { name: "name", label: "Name", required: true },
    { name: "phone", label: "Phone", required: true, hint: "e.g. +91 90000 00001" },
    { name: "email", label: "Email", type: "email" },
    { name: "note", label: "Note", type: "textarea" },
  ];
}

async function Inbox({ searchParams }: { searchParams: Search }) {
  const params = await searchParams;
  const q = one(params.q).trim();
  const page = Math.max(1, Number(one(params.page)) || 1);
  const meResult = await load(getMe());
  if (meResult.error) return <ErrorNotice error={meResult.error} />;
  const me = meResult.data;
  const views = viewsFor(me.role);
  const view = views.find((v) => v.id === one(params.view))?.id ?? "all";

  const query = new URLSearchParams({ view, page: String(page), ...(q ? { q } : {}) });
  const result = await load(Promise.all([apiGet<LeadPage>(`/leads?${query}`), addLeadFields(me)]));
  if (result.error) return <ErrorNotice error={result.error} />;
  const [{ leads, total, pageSize }, fields] = result.data;
  const pages = Math.max(1, Math.ceil(total / pageSize));

  return (
    <div className="space-y-6">
      {one(params.deleted) === "1" && (
        <p role="status" className="rounded-lg border border-border bg-card px-4 py-2 text-sm">Lead deleted.</p>
      )}
      <nav aria-label="Lead views" className="flex flex-wrap gap-2">
        {views.map((v) => (
          <Link
            key={v.id}
            href={href(v.id, q)}
            aria-current={v.id === view ? "page" : undefined}
            className={`rounded-full border px-3 py-1 text-sm ${v.id === view ? "border-primary bg-primary text-primary-foreground" : "border-input bg-card hover:border-primary"}`}
          >
            {v.label}
          </Link>
        ))}
      </nav>
      <form action="/leads" className="flex gap-2">
        {view !== "all" && <input type="hidden" name="view" value={view} />}
        <input name="q" defaultValue={q} placeholder="Search by name or phone" aria-label="Search leads" className="w-full max-w-sm rounded-md border border-input bg-card px-3 py-2 text-sm" />
        <button type="submit" className="rounded-md border border-input bg-card px-4 py-2 text-sm">Search</button>
      </form>
      <LeadTable leads={leads} showClient={me.role === "SUPER_ADMIN"} empty={q ? "No leads match that search." : "No leads here."} />
      {pages > 1 && (
        <nav aria-label="Pages" className="flex items-center gap-4 text-sm">
          {page > 1 && <Link href={href(view, q, page - 1)} className="underline">Previous</Link>}
          <span className="text-muted-foreground">Page {page} of {pages} · {total} leads</span>
          {page < pages && <Link href={href(view, q, page + 1)} className="underline">Next</Link>}
        </nav>
      )}
      <CreateForm title="Add a lead" path="/leads" submitLabel="Add lead" fields={fields} openCreated={{ key: "lead", href: "/leads/" }} />
    </div>
  );
}

export default function LeadsPage({ searchParams }: PageProps<"/leads">) {
  return (
    <>
      <PageTitle title="Leads" text="Every lead you are allowed to see." />
      <Suspense fallback={<Loading />}><Inbox searchParams={searchParams} /></Suspense>
    </>
  );
}
