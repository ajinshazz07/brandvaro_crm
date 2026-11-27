import Link from "next/link";
import { Suspense } from "react";
import { ErrorNotice, LeadTable, Loading, PageTitle } from "@/components/ui";
import { apiGet, getMe, load } from "@/lib/api";
import { type LeadPage, type LeadView, viewsFor } from "@/lib/api-types";

async function Overview() {
  const result = await load(
    Promise.all([getMe(), apiGet<{ counts: Record<LeadView, number> }>("/leads/summary"), apiGet<LeadPage>("/leads")]),
  );
  if (result.error) return <ErrorNotice error={result.error} />;
  const [me, { counts }, { leads }] = result.data;
  return (
    <>
      <div className="grid grid-cols-2 gap-4 lg:grid-cols-3">
        {viewsFor(me.role).map((v) => (
          <Link key={v.id} href={v.id === "all" ? "/leads" : `/leads?view=${v.id}`} className="rounded-lg border border-border bg-card p-5 hover:border-primary">
            <p className="text-sm text-muted-foreground">{v.label}</p>
            <p className="mt-2 text-3xl font-semibold tabular-nums">{counts[v.id]}</p>
          </Link>
        ))}
      </div>
      <h2 className="mt-8 mb-3 text-lg font-semibold">Latest leads</h2>
      <LeadTable leads={leads.slice(0, 5)} showClient={me.role === "SUPER_ADMIN"} empty="No leads yet. Add one under Leads." />
    </>
  );
}

export default function DashboardPage() {
  return (
    <>
      <PageTitle title="Dashboard" text="Click a number to see the leads behind it." />
      <Suspense fallback={<Loading />}><Overview /></Suspense>
    </>
  );
}
