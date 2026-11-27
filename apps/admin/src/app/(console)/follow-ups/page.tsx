import type { Metadata } from "next";
import { Suspense } from "react";
import { ErrorNotice, LeadTable, Loading, PageTitle } from "@/components/ui";
import { apiGet, getMe, load } from "@/lib/api";
import type { ApiLead, LeadPage } from "@/lib/api-types";

export const metadata: Metadata = { title: "Follow-ups" };

// Earliest first. Sorted per page: the API orders by date received.
const byDue = (leads: ApiLead[]) =>
  [...leads].sort((x, y) => (x.followUps[0]?.dueAt ?? "").localeCompare(y.followUps[0]?.dueAt ?? ""));

async function Lists() {
  const result = await load(Promise.all([getMe(), apiGet<LeadPage>("/leads?view=due-today"), apiGet<LeadPage>("/leads?view=missed")]));
  if (result.error) return <ErrorNotice error={result.error} />;
  const [me, today, missed] = result.data;
  const showClient = me.role === "SUPER_ADMIN";
  return (
    <>
      <h2 className="mb-3 text-lg font-semibold">Due today ({today.total})</h2>
      <LeadTable leads={byDue(today.leads)} showClient={showClient} empty="Nothing due today." />
      <h2 className="mt-8 mb-3 text-lg font-semibold text-destructive">Missed ({missed.total})</h2>
      <LeadTable leads={byDue(missed.leads)} showClient={showClient} empty="No missed follow-ups." />
    </>
  );
}

export default function FollowUpsPage() {
  return (
    <>
      <PageTitle title="Follow-ups" text="Calls due today and calls that were missed, by each client's own day." />
      <Suspense fallback={<Loading />}><Lists /></Suspense>
    </>
  );
}
