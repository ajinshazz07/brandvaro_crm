import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { CreateForm } from "@/components/forms";
import { ErrorNotice, Loading } from "@/components/ui";
import { apiGet, getMe, load } from "@/lib/api";
import { type ApiBranch, type ApiUser, ROLE_LABEL } from "@/lib/api-types";

export const metadata: Metadata = { title: "Edit user" };

async function Editor({ params }: { params: PageProps<"/staff/[id]">["params"] }) {
  const { id } = await params;
  const result = await load(
    Promise.all([getMe(), apiGet<{ users: ApiUser[] }>("/users"), apiGet<{ branches: ApiBranch[] }>("/branches")]),
  );
  if (result.error) return <ErrorNotice error={result.error} />;
  const [me, { users }, { branches }] = result.data;
  const target = users.find((u) => u.id === id);
  if (!target) return <ErrorNotice error={{ message: "User not found." }} />;
  if (target.id === me.id) return <ErrorNotice error={{ message: "Change your own password under My account." }} />;
  if (target.role === "SUPER_ADMIN") return <ErrorNotice error={{ message: "Super admins cannot be changed here." }} />;

  return (
    <div className="max-w-2xl space-y-6">
      <h1 className="text-2xl font-semibold">{target.name}</h1>
      {me.permissions.includes("user.manage") && (
        <CreateForm
          title="Name, role and branch"
          path={`/users/${target.id}`}
          method="PATCH"
          submitLabel="Save"
          fields={[
            { name: "name", label: "Name", required: true, defaultValue: target.name },
            {
              name: "role",
              label: "Role",
              required: true,
              defaultValue: target.role,
              options: (["TELECALLER", "MANAGER", "CLIENT_ADMIN"] as const).map((r) => ({ value: r, label: ROLE_LABEL[r] })),
            },
            {
              name: "branchId",
              label: "Branch",
              defaultValue: target.branchId ?? "",
              hint: "Required for managers and telecallers",
              options: branches.filter((b) => b.isActive && b.tenantId === target.tenantId).map((b) => ({ value: b.id, label: b.name })),
            },
          ]}
        />
      )}
      {me.permissions.includes("user.credentials") && (
        <CreateForm
          title="Sign-in details"
          path={`/users/${target.id}/credentials`}
          method="PATCH"
          submitLabel="Change sign-in details"
          fields={[
            { name: "email", label: "Username (email)", type: "email", required: true, defaultValue: target.email },
            {
              name: "temporaryPassword",
              label: "New temporary password",
              type: "password",
              minLength: 12,
              hint: "Leave empty to keep their password. Give it to them privately; they must change it at next sign-in.",
            },
            {
              name: "yourPassword",
              label: "Your own password",
              type: "password",
              required: true,
              autoComplete: "current-password",
              hint: "To confirm it is you. This signs the user out everywhere.",
            },
          ]}
        />
      )}
    </div>
  );
}

export default function EditUserPage({ params }: PageProps<"/staff/[id]">) {
  return (
    <>
      <Link href="/staff" className="mb-4 inline-block text-sm text-muted-foreground hover:underline">← Staff</Link>
      <Suspense fallback={<Loading />}><Editor params={params} /></Suspense>
    </>
  );
}
