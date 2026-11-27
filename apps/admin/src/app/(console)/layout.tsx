import { Suspense } from "react";
import { BackendStatus } from "@/components/BackendStatus";
import { Nav } from "@/components/Nav";
import { Session } from "@/components/Session";
import { getMe, load } from "@/lib/api";
import { ROLE_LABEL } from "@/lib/api-types";

async function AccountNav() {
  const { data } = await load(getMe());
  return <Nav role={data?.role} />;
}

async function AccountName() {
  const { data } = await load(getMe());
  if (!data) return null;
  return (
    <p className="text-xs text-slate-600">
      <span className="block text-sm font-medium text-slate-900">{data.name}</span>
      {ROLE_LABEL[data.role]}
    </p>
  );
}

export default function ConsoleLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex min-h-screen flex-col lg:flex-row">
      <aside className="flex flex-col gap-4 border-b border-slate-200 bg-white p-4 lg:w-60 lg:shrink-0 lg:border-r lg:border-b-0">
        <p className="px-3 text-lg font-bold">Auto Lead Pro</p>
        <Suspense fallback={<Nav />}>
          <AccountNav />
        </Suspense>
        <div className="space-y-3 px-3 lg:mt-auto">
          <Suspense fallback={<p className="text-xs text-slate-500">Checking backend…</p>}>
            <BackendStatus />
          </Suspense>
          <Suspense>
            <AccountName />
          </Suspense>
          <Session />
        </div>
      </aside>
      <div className="min-w-0 flex-1">
        <main className="mx-auto max-w-6xl p-4 sm:p-8">{children}</main>
      </div>
    </div>
  );
}
