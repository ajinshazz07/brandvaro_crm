import { Suspense } from "react";
import Link from "next/link";
import { BackendStatus } from "@/components/BackendStatus";
import { Brand } from "@/components/Brand";
import { MobileMenu } from "@/components/MobileMenu";
import { Nav } from "@/components/Nav";
import { Session } from "@/components/Session";
import { Separator } from "@/components/ui/separator";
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
    <div className="flex items-center gap-3 px-2">
      <span aria-hidden className="grid size-8 shrink-0 place-items-center rounded-full bg-muted text-xs font-semibold">
        {data.name.split(/\s+/).map((w) => w[0]).slice(0, 2).join("").toUpperCase()}
      </span>
      <div className="min-w-0">
        <p className="truncate text-sm font-medium">{data.name}</p>
        <p className="truncate text-xs text-muted-foreground">{ROLE_LABEL[data.role]}</p>
      </div>
    </div>
  );
}

/** Rendered twice: fixed on wide screens, inside the slide-in menu on narrow ones. */
function Sidebar() {
  return (
    <div className="flex h-full flex-col gap-6 p-4">
      <div className="px-2 pt-1"><Brand /></div>
      <Suspense fallback={<Nav />}>
        <AccountNav />
      </Suspense>
      <div className="mt-auto space-y-3">
        <div className="px-2">
          <Suspense fallback={<p className="text-xs text-muted-foreground">Checking connection…</p>}>
            <BackendStatus />
          </Suspense>
        </div>
        <Separator />
        <Suspense>
          <AccountName />
        </Suspense>
        <Link href="/account" className="block rounded-lg px-2 py-1 text-sm text-muted-foreground hover:bg-muted hover:text-foreground">
          My account
        </Link>
        <Session />
      </div>
    </div>
  );
}

export default function ConsoleLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="min-h-screen">
      <aside className="fixed inset-y-0 left-0 hidden w-64 border-r bg-sidebar lg:block">
        <Sidebar />
      </aside>
      <header className="sticky top-0 z-40 flex h-14 items-center gap-2 border-b bg-background/95 px-2 backdrop-blur lg:hidden">
        <MobileMenu>
          <Sidebar />
        </MobileMenu>
        <Brand />
      </header>
      <div className="lg:pl-64">
        <main className="mx-auto max-w-6xl px-4 py-6 sm:px-8 sm:py-8">{children}</main>
      </div>
    </div>
  );
}
