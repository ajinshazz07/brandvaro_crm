import { Check, Minus } from "lucide-react";
import type { Metadata } from "next";
import { Suspense } from "react";
import { ErrorNotice, Loading, PageTitle, Table } from "@/components/ui";
import { apiGet, load } from "@/lib/api";
import type { ApiRoles } from "@/lib/api-types";

export const metadata: Metadata = { title: "Roles & permissions" };

const REACH = {
  GLOBAL: "All clients",
  TENANT: "Own client",
  BRANCH: "Own branches",
  OWN: "Own and unassigned leads",
} as const;

async function Matrix() {
  const result = await load(apiGet<ApiRoles>("/roles"));
  if (result.error) return <ErrorNotice error={result.error} />;
  const { roles, permissions } = result.data;
  return (
    <Table head={["Permission", ...roles.map((r) => r.name)]}>
      <tr className="bg-muted/30">
        <td className="font-medium">Records reached</td>
        {roles.map((r) => <td key={r.key} className="text-muted-foreground">{REACH[r.scope]}</td>)}
      </tr>
      {permissions.map((p) => (
        <tr key={p.key}>
          <td>
            <span className="font-medium">{p.description}</span>
            <div className="text-xs text-muted-foreground">{p.key}</div>
          </td>
          {roles.map((r) => (
            <td key={r.key}>
              {r.permissions.includes(p.key) ? (
                <Check role="img" aria-label="Allowed" className="size-4 text-emerald-600" />
              ) : (
                <Minus role="img" aria-label="Not allowed" className="size-4 text-muted-foreground/50" />
              )}
            </td>
          ))}
        </tr>
      ))}
    </Table>
  );
}

export default function RolesPage() {
  return (
    <>
      <PageTitle title="Roles & permissions" text="What each role can do. View only: changes are made by developers." />
      <Suspense fallback={<Loading />}><Matrix /></Suspense>
    </>
  );
}
