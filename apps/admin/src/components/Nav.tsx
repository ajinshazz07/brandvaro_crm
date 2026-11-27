"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { Suspense } from "react";
import type { Role } from "@/lib/api-types";

const ADMINS: Role[] = ["SUPER_ADMIN", "CLIENT_ADMIN"];

// Hiding a link is a convenience. The API decides what each role may see.
const links: { href: string; label: string; roles?: Role[] }[] = [
  { href: "/", label: "Dashboard" },
  { href: "/leads", label: "Leads" },
  { href: "/follow-ups", label: "Follow-ups" },
  { href: "/staff", label: "Staff", roles: [...ADMINS, "MANAGER"] },
  { href: "/clients", label: "Clients & branches", roles: ADMINS },
  { href: "/integrations", label: "Integrations", roles: ADMINS },
];

function Links({ pathname, role }: { pathname: string; role?: Role }) {
  return links
    .filter((l) => !l.roles || (role && l.roles.includes(role)))
    .map((l) => {
      const active = l.href === "/" ? pathname === "/" : pathname.startsWith(l.href);
      return (
        <Link
          key={l.href}
          href={l.href}
          aria-current={active ? "page" : undefined}
          className={`rounded-md px-3 py-2 text-sm font-medium whitespace-nowrap ${active ? "bg-slate-900 text-white" : "text-slate-600 hover:bg-slate-200"}`}
        >
          {l.href === "/clients" && role === "CLIENT_ADMIN" ? "Branches" : l.label}
        </Link>
      );
    });
}

function ActiveLinks({ role }: { role?: Role }) {
  return <Links pathname={usePathname()} role={role} />;
}

export function Nav({ role }: { role?: Role }) {
  return (
    <nav aria-label="Main" className="flex gap-1 overflow-x-auto lg:flex-col">
      <Suspense fallback={<Links pathname="" role={role} />}>
        <ActiveLinks role={role} />
      </Suspense>
    </nav>
  );
}
