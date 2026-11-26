import type { Metadata } from "next";
import { Suspense } from "react";
import { Loading, PageTitle, Table } from "@/components/ui";
import { getBranches, getClients, getLeads, getStaff } from "@/lib/data";

export const metadata: Metadata = { title: "Clients & branches" };

async function List() {
  const [clients, branches, staff, leads] = await Promise.all([getClients(), getBranches(), getStaff(), getLeads()]);
  return (
    <Table head={["Client", "Branch", "Staff", "Leads"]}>
      {branches.map((b) => (
        <tr key={b.id}>
          <td className="font-medium">{clients.find((c) => c.id === b.clientId)?.name}</td>
          <td>{b.name}</td>
          <td className="tabular-nums">{staff.filter((s) => s.branchId === b.id).length}</td>
          <td className="tabular-nums">{leads.filter((l) => l.branchId === b.id).length}</td>
        </tr>
      ))}
    </Table>
  );
}

export default function ClientsPage() {
  return (
    <>
      <PageTitle title="Clients & branches" text="Each client sees only its own data." />
      <Suspense fallback={<Loading />}><List /></Suspense>
    </>
  );
}
