"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { Suspense } from "react";

const links = [
  { href: "/", label: "Dashboard" },
  { href: "/leads", label: "Leads" },
  { href: "/follow-ups", label: "Follow-ups" },
  { href: "/staff", label: "Staff" },
  { href: "/clients", label: "Clients & branches" },
  { href: "/integrations", label: "Integrations" },
];

function Links({ pathname }: { pathname: string }) {
  return links.map((l) => {
    const active = l.href === "/" ? pathname === "/" : pathname.startsWith(l.href);
    return (
      <Link
        key={l.href}
        href={l.href}
        aria-current={active ? "page" : undefined}
        className={`rounded-md px-3 py-2 text-sm font-medium whitespace-nowrap ${active ? "bg-slate-900 text-white" : "text-slate-600 hover:bg-slate-200"}`}
      >
        {l.label}
      </Link>
    );
  });
}

function ActiveLinks() {
  return <Links pathname={usePathname()} />;
}

export function Nav() {
  return (
    <nav aria-label="Main" className="flex gap-1 overflow-x-auto lg:flex-col">
      <Suspense fallback={<Links pathname="" />}>
        <ActiveLinks />
      </Suspense>
    </nav>
  );
}
