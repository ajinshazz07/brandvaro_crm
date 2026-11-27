import type { Metadata } from "next";
import { Suspense } from "react";
import { ActiveToggle, CreateForm, type Field, RenameButton } from "@/components/forms";
import { ActiveBadge, Empty, ErrorNotice, Loading, PageTitle, Table } from "@/components/ui";
import { apiGet, getMe, load } from "@/lib/api";
import type { ApiBranch, ApiTenant } from "@/lib/api-types";

export const metadata: Metadata = { title: "Clients & branches" };

async function Content() {
  const result = await load(
    Promise.all([getMe(), apiGet<{ tenants: ApiTenant[] }>("/tenants"), apiGet<{ branches: ApiBranch[] }>("/branches")]),
  );
  if (result.error) return <ErrorNotice error={result.error} />;
  const [me, { tenants }, { branches }] = result.data;
  const isSuper = me.role === "SUPER_ADMIN";

  const branchFields: Field[] = [
    ...(isSuper
      ? [{ name: "tenantId", label: "Client", required: true, options: tenants.filter((t) => t.isActive).map((t) => ({ value: t.id, label: t.name })) }]
      : []),
    { name: "name", label: "Branch name", required: true },
  ];

  return (
    <div className="space-y-10">
      {isSuper && (
        <section className="space-y-4">
          <h2 className="text-lg font-semibold">Clients</h2>
          {tenants.length === 0 ? (
            <Empty text="No clients yet. Add the first one below." />
          ) : (
            <Table head={["Client", "Time zone", "Branches", "Active users", "Status", ""]}>
              {tenants.map((t) => (
                <tr key={t.id}>
                  <td className="font-medium">{t.name}</td>
                  <td>{t.timeZone}</td>
                  <td className="tabular-nums">{t._count.branches}</td>
                  <td className="tabular-nums">{t._count.users}</td>
                  <td><ActiveBadge active={t.isActive} /></td>
                  <td className="text-right">
                    <RenameButton path={`/tenants/${t.id}`} name={t.name} />
                    <ActiveToggle path={`/tenants/${t.id}`} active={t.isActive} name={t.name} warning="All of its users are signed out at once." />
                  </td>
                </tr>
              ))}
            </Table>
          )}
          <CreateForm
            title="Add a client"
            path="/tenants"
            submitLabel="Add client"
            fields={[
              { name: "name", label: "Client name", required: true },
              { name: "timeZone", label: "Time zone", required: true, defaultValue: "Asia/Kolkata", hint: "Used for due dates, e.g. Asia/Kolkata" },
            ]}
          />
        </section>
      )}

      <section className="space-y-4">
        <h2 className="text-lg font-semibold">Branches</h2>
        {branches.length === 0 ? (
          <Empty text="No branches yet. Add the first one below." />
        ) : (
          <Table head={[...(isSuper ? ["Client"] : []), "Branch", "Active users", "Status", ""]}>
            {branches.map((b) => (
              <tr key={b.id}>
                {isSuper && <td>{b.tenant.name}</td>}
                <td className="font-medium">{b.name}</td>
                <td className="tabular-nums">{b._count.users}</td>
                <td><ActiveBadge active={b.isActive} /></td>
                <td className="text-right">
                  <RenameButton path={`/branches/${b.id}`} name={b.name} />
                  <ActiveToggle path={`/branches/${b.id}`} active={b.isActive} name={b.name} />
                </td>
              </tr>
            ))}
          </Table>
        )}
        <CreateForm title="Add a branch" path="/branches" submitLabel="Add branch" fields={branchFields} />
      </section>
    </div>
  );
}

export default function ClientsPage() {
  return (
    <>
      <PageTitle title="Clients & branches" text="Each client sees only its own data." />
      <Suspense fallback={<Loading />}><Content /></Suspense>
    </>
  );
}
