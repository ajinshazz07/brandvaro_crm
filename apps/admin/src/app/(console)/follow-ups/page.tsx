import type { Metadata } from "next";
import { Suspense } from "react";
import { LeadTable, Loading, PageTitle, SampleNotice } from "@/components/ui";
import { getLeads } from "@/lib/data";

export const metadata: Metadata = { title: "Follow-ups" };

async function Lists() {
  const [today, missed] = await Promise.all([getLeads("due-today"), getLeads("missed")]);
  return (
    <>
      <h2 className="mb-3 text-lg font-semibold">Due today ({today.length})</h2>
      <LeadTable leads={today} />
      <h2 className="mt-8 mb-3 text-lg font-semibold text-red-700">Missed ({missed.length})</h2>
      <LeadTable leads={missed} />
    </>
  );
}

export default function FollowUpsPage() {
  return (
    <>
      <SampleNotice />
      <PageTitle title="Follow-ups" text="Calls due today and calls that were missed." />
      <Suspense fallback={<Loading />}><Lists /></Suspense>
    </>
  );
}
