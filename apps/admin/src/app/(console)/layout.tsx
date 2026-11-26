import Link from "next/link";
import { Suspense } from "react";
import { BackendStatus } from "@/components/BackendStatus";
import { Nav } from "@/components/Nav";

export default function ConsoleLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex min-h-screen flex-col lg:flex-row">
      <aside className="flex flex-col gap-4 border-b border-slate-200 bg-white p-4 lg:w-60 lg:shrink-0 lg:border-r lg:border-b-0">
        <p className="px-3 text-lg font-bold">Auto Lead Pro</p>
        <Nav />
        <div className="space-y-3 px-3 lg:mt-auto">
          <Suspense fallback={<p className="text-xs text-slate-500">Checking backend…</p>}>
            <BackendStatus />
          </Suspense>
          <Link href="/login" className="text-sm text-slate-600 hover:underline">Sign out</Link>
        </div>
      </aside>
      <div className="min-w-0 flex-1">
        <p className="border-b border-amber-200 bg-amber-50 px-4 py-2 text-center text-xs text-amber-900">
          Sample data only. Nothing here is saved or comes from the database yet.
        </p>
        <main className="mx-auto max-w-6xl p-4 sm:p-8">{children}</main>
      </div>
    </div>
  );
}
