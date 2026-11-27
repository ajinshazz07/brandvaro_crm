import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { LeadTable, Loading, PageTitle, SampleNotice } from "@/components/ui";
import { getLeads, VIEWS } from "@/lib/data";

export const metadata: Metadata = { title: "Leads" };

async function Inbox({ searchParams }: { searchParams: PageProps<"/leads">["searchParams"] }) {
  const { view } = await searchParams;
  const active = VIEWS.find((v) => v.id === view)?.id ?? "all";
  return (
    <>
      <nav aria-label="Lead views" className="mb-4 flex flex-wrap gap-2">
        {VIEWS.map((v) => (
          <Link
            key={v.id}
            href={v.id === "all" ? "/leads" : `/leads?view=${v.id}`}
            aria-current={v.id === active ? "page" : undefined}
            className={`rounded-full border px-3 py-1 text-sm ${v.id === active ? "border-slate-900 bg-slate-900 text-white" : "border-slate-300 bg-white hover:border-slate-900"}`}
          >
            {v.label}
          </Link>
        ))}
      </nav>
      <LeadTable leads={await getLeads(active)} />
    </>
  );
}

export default function LeadsPage({ searchParams }: PageProps<"/leads">) {
  return (
    <>
      <SampleNotice />
      <PageTitle title="Leads" text="Lead inbox across all clients and branches." />
      <Suspense fallback={<Loading />}><Inbox searchParams={searchParams} /></Suspense>
    </>
  );
}
