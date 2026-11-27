import Link from "next/link";
import { Suspense } from "react";
import { LeadTable, Loading, PageTitle, SampleNotice } from "@/components/ui";
import { getLeads, VIEWS } from "@/lib/data";

async function Overview() {
  const counts = await Promise.all(VIEWS.map(async (v) => ({ ...v, count: (await getLeads(v.id)).length })));
  const recent = (await getLeads()).slice(0, 5);
  return (
    <>
      <div className="grid grid-cols-2 gap-4 lg:grid-cols-3">
        {counts.map((v) => (
          <Link key={v.id} href={v.id === "all" ? "/leads" : `/leads?view=${v.id}`} className="rounded-lg border border-slate-200 bg-white p-5 hover:border-slate-900">
            <p className="text-sm text-slate-600">{v.label}</p>
            <p className="mt-2 text-3xl font-semibold tabular-nums">{v.count}</p>
          </Link>
        ))}
      </div>
      <h2 className="mt-8 mb-3 text-lg font-semibold">Latest leads</h2>
      <LeadTable leads={recent} />
    </>
  );
}

export default function DashboardPage() {
  return (
    <>
      <SampleNotice />
      <PageTitle title="Dashboard" text="Click a number to see the leads behind it." />
      <Suspense fallback={<Loading />}><Overview /></Suspense>
    </>
  );
}
