import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ActiveToggle, CreateForm, type Field } from "@/components/forms";
import { ActiveBadge, Empty, ErrorNotice, Loading, PageTitle, Table } from "@/components/ui";
import { apiGet, getMe, load } from "@/lib/api";
import { type ApiBranch, type ApiTenant, type ApiUser, type Me, ROLE_LABEL } from "@/lib/api-types";

export const metadata: Metadata = { title: "Staff" };

async function fetchAll(me: Me) {
  return Promise.all([
    apiGet<{ users: ApiUser[] }>("/users"),
    apiGet<{ branches: ApiBranch[] }>("/branches"),
    me.role === "SUPER_ADMIN" ? apiGet<{ tenants: ApiTenant[] }>("/tenants") : { tenants: [] },
  ]);
}

async function Content() {
  const result = await load(getMe().then(async (me) => [me, ...(await fetchAll(me))] as const));
  if (result.error) return <ErrorNotice error={result.error} />;
  const [me, { users }, { branches }, { tenants }] = result.data;
  const isSuper = me.role === "SUPER_ADMIN";
  const canManage = isSuper || me.role === "CLIENT_ADMIN";

  const fields: Field[] = [
    ...(isSuper
      ? [{ name: "tenantId", label: "Client", required: true, options: tenants.filter((t) => t.isActive).map((t) => ({ value: t.id, label: t.name })) }]
      : []),
    {
      name: "role",
      label: "Role",
      required: true,
      options: (["TELECALLER", "MANAGER", "CLIENT_ADMIN"] as const).map((r) => ({ value: r, label: ROLE_LABEL[r] })),
    },
    {
      name: "branchId",
      label: "Branch",
      hint: "Required for managers and telecallers",
      options: branches.filter((b) => b.isActive).map((b) => ({ value: b.id, label: isSuper ? `${b.tenant.name} · ${b.name}` : b.name })),
    },
    { name: "name", label: "Full name", required: true },
    { name: "email", label: "Email", type: "email", required: true },
    { name: "password", label: "First password", type: "password", required: true, minLength: 12, hint: "At least 12 characters. Give it to them privately." },
  ];

  return (
    <div className="space-y-8">
      {users.length === 0 ? (
        <Empty text="No users yet." />
      ) : (
        <Table head={["Name", "Role", ...(isSuper ? ["Client"] : []), "Branch", "Status", ""]}>
          {users.map((u) => (
            <tr key={u.id}>
              <td><span className="font-medium">{u.name}</span><div className="text-xs text-muted-foreground">{u.email}</div></td>
              <td>{ROLE_LABEL[u.role]}</td>
              {isSuper && <td>{u.tenant?.name ?? "—"}</td>}
              <td>{u.branch?.name ?? "—"}</td>
              <td><ActiveBadge active={u.isActive} /></td>
              <td className="text-right">
                {canManage && u.role !== "SUPER_ADMIN" && u.id !== me.id && (
                  <span className="inline-flex items-center gap-3">
                    <Link href={`/staff/${u.id}`} className="text-sm underline">Edit</Link>
                    <ActiveToggle path={`/users/${u.id}`} active={u.isActive} name={u.name} warning="They are signed out at once." />
                  </span>
                )}
              </td>
            </tr>
          ))}
        </Table>
      )}
      {canManage && <CreateForm title="Add a user" path="/users" submitLabel="Add user" fields={fields} />}
    </div>
  );
}

export default function StaffPage() {
  return (
    <>
      <PageTitle title="Staff" text="Who can sign in, and what they can see." />
      <Suspense fallback={<Loading />}><Content /></Suspense>
    </>
  );
}
