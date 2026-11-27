import type { Metadata } from "next";
import { Suspense } from "react";
import { ErrorNotice, Loading, PageTitle } from "@/components/ui";
import { getMe, load } from "@/lib/api";
import { ROLE_LABEL } from "@/lib/api-types";
import { ChangePasswordForm } from "./ChangePasswordForm";

export const metadata: Metadata = { title: "My account" };

async function Account() {
  const { data: me, error } = await load(getMe());
  if (error) return <ErrorNotice error={error} />;
  return (
    <div className="space-y-4">
      {me.mustChangePassword && (
        <p role="status" className="max-w-md rounded-lg bg-warning px-4 py-3 text-sm text-warning-foreground">
          You signed in with a temporary password. Choose your own to continue.
        </p>
      )}
      <p className="text-sm text-muted-foreground">
        Username: <span className="font-medium text-foreground">{me.email}</span> · {ROLE_LABEL[me.role]}
      </p>
      <ChangePasswordForm />
    </div>
  );
}

export default function AccountPage() {
  return (
    <>
      <PageTitle title="My account" text="Your sign-in details." />
      <Suspense fallback={<Loading />}><Account /></Suspense>
    </>
  );
}
