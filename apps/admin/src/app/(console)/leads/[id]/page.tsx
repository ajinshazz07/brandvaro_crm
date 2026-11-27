import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { Loading, SampleNotice, StatusBadge } from "@/components/ui";
import { branchName, getLead, staffName } from "@/lib/data";

export const metadata: Metadata = { title: "Lead details" };

async function Details({ params }: { params: PageProps<"/leads/[id]">["params"] }) {
  const lead = await getLead((await params).id);
  if (!lead) notFound();
  const facts = [
    ["Phone", lead.phone],
    ["Source", lead.source],
    ["Branch", branchName(lead.branchId)],
    ["Assigned to", staffName(lead.assigneeId)],
    ["Received", lead.createdOn],
    ["Follow-up", lead.followUpOn ?? "—"],
  ];
  return (
    <>
      <div className="mb-6 flex flex-wrap items-center gap-3">
        <h1 className="text-2xl font-semibold">{lead.name}</h1>
        <StatusBadge status={lead.status} />
      </div>
      <div className="grid gap-6 md:grid-cols-2">
        <dl className="rounded-lg border border-slate-200 bg-white p-5 text-sm">
          {facts.map(([label, value]) => (
            <div key={label} className="flex justify-between gap-4 py-1.5">
              <dt className="text-slate-500">{label}</dt>
              <dd className="font-medium">{value}</dd>
            </div>
          ))}
        </dl>
        <section className="rounded-lg border border-slate-200 bg-white p-5">
          <h2 className="mb-3 text-sm font-semibold">Activity timeline</h2>
          <ol className="space-y-3 border-l border-slate-200 pl-4 text-sm">
            {lead.activity.map((a, i) => (
              <li key={i}><p>{a.text}</p><p className="text-xs text-slate-500">{a.on}</p></li>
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
      <SampleNotice />
      <Link href="/leads" className="mb-4 inline-block text-sm text-slate-600 hover:underline">← All leads</Link>
      <Suspense fallback={<Loading />}><Details params={params} /></Suspense>
    </>
  );
}
