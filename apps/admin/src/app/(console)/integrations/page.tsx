import type { Metadata } from "next";
import { Suspense } from "react";
import { Loading, PageTitle, SampleNotice } from "@/components/ui";
import { getIntegrations } from "@/lib/data";

export const metadata: Metadata = { title: "Integrations" };

async function List() {
  const items = await getIntegrations();
  return (
    <ul className="grid gap-4 md:grid-cols-3">
      {items.map((i) => (
        <li key={i.name} className="rounded-lg border border-slate-200 bg-white p-5">
          <h2 className="font-semibold">{i.name}</h2>
          <p className="mt-1 text-sm text-slate-600">{i.purpose}</p>
          <p className="mt-4 text-xs font-medium text-slate-500">{i.connected ? "Connected" : "Not connected"}</p>
        </li>
      ))}
    </ul>
  );
}

export default function IntegrationsPage() {
  return (
    <>
      <SampleNotice />
      <PageTitle title="Integrations" text="Where leads come from and how staff are notified." />
      <Suspense fallback={<Loading />}><List /></Suspense>
    </>
  );
}
