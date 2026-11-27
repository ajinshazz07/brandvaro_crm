"use client";

import { Building2, CalendarClock, Inbox, LayoutDashboard, type LucideIcon, Plug, ShieldCheck, Users } from "lucide-react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { Suspense } from "react";
import { cn } from "@/lib/utils";
import type { Role } from "@/lib/api-types";

const ADMINS: Role[] = ["SUPER_ADMIN", "CLIENT_ADMIN"];

// Hiding a link is a convenience. The API decides what each role may see.
const links: { href: string; label: string; icon: LucideIcon; roles?: Role[] }[] = [
  { href: "/", label: "Dashboard", icon: LayoutDashboard },
  { href: "/leads", label: "Leads", icon: Inbox },
  { href: "/follow-ups", label: "Follow-ups", icon: CalendarClock },
  { href: "/staff", label: "Staff", icon: Users, roles: [...ADMINS, "MANAGER"] },
  { href: "/clients", label: "Clients & branches", icon: Building2, roles: ADMINS },
  { href: "/integrations", label: "Integrations", icon: Plug, roles: ADMINS },
  { href: "/roles", label: "Roles & permissions", icon: ShieldCheck, roles: ["SUPER_ADMIN"] },
];

function Links({ pathname, role }: { pathname: string; role?: Role }) {
  return links
    .filter((l) => !l.roles || (role && l.roles.includes(role)))
    .map(({ href, label, icon: Icon }) => {
      const active = href === "/" ? pathname === "/" : pathname.startsWith(href);
      return (
        <Link
          key={href}
          href={href}
          aria-current={active ? "page" : undefined}
          className={cn(
            "flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition-colors",
            active ? "bg-sidebar-accent text-sidebar-accent-foreground" : "text-muted-foreground hover:bg-muted hover:text-foreground",
          )}
        >
          <Icon aria-hidden className="size-4" />
          {href === "/clients" && role === "CLIENT_ADMIN" ? "Branches" : label}
        </Link>
      );
    });
}

function ActiveLinks({ role }: { role?: Role }) {
  return <Links pathname={usePathname()} role={role} />;
}

export function Nav({ role }: { role?: Role }) {
  return (
    <nav aria-label="Main" className="flex flex-col gap-1">
      <Suspense fallback={<Links pathname="" role={role} />}>
        <ActiveLinks role={role} />
      </Suspense>
    </nav>
  );
}
