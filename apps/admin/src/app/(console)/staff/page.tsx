import type { Metadata } from "next";
import { Suspense } from "react";
import { Loading, PageTitle, Table } from "@/components/ui";
import { branchName, getLeads, getStaff } from "@/lib/data";

export const metadata: Metadata = { title: "Staff" };

async function List() {
  const [staff, leads] = await Promise.all([getStaff(), getLeads()]);
  return (
    <Table head={["Name", "Role", "Branch", "Leads", "Sold"]}>
      {staff.map((s) => {
        const mine = leads.filter((l) => l.assigneeId === s.id);
        return (
          <tr key={s.id}>
            <td className="font-medium">{s.name}</td>
            <td>{s.role}</td>
            <td>{branchName(s.branchId)}</td>
            <td className="tabular-nums">{mine.length}</td>
            <td className="tabular-nums">{mine.filter((l) => l.status === "sold").length}</td>
          </tr>
        );
      })}
    </Table>
  );
}

export default function StaffPage() {
  return (
    <>
      <PageTitle title="Staff" text="Team members and their lead counts." />
      <Suspense fallback={<Loading />}><List /></Suspense>
    </>
  );
}
