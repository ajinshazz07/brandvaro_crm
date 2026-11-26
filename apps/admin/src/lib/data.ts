import { branches, clients, integrations, leads, SAMPLE_TODAY, staff } from "./sample-data";
import type { Lead } from "./types";

// The only file pages read data from. Replace the bodies with API calls later.
// Dashboard tiles and the lists they link to share `matchesView`, so their
// numbers cannot disagree.

export type LeadView = "all" | "needs-routing" | "new" | "due-today" | "missed" | "sold";

export const VIEWS: { id: LeadView; label: string }[] = [
  { id: "all", label: "All leads" },
  { id: "needs-routing", label: "Needs routing" },
  { id: "new", label: "New" },
  { id: "due-today", label: "Due today" },
  { id: "missed", label: "Missed follow-ups" },
  { id: "sold", label: "Sold" },
];

export function matchesView(l: Lead, view: LeadView): boolean {
  switch (view) {
    case "all": return true;
    case "needs-routing": return l.branchId === null;
    case "new": return l.status === "new";
    case "due-today": return l.status === "follow-up" && l.followUpOn === SAMPLE_TODAY;
    case "missed": return l.status === "follow-up" && l.followUpOn !== null && l.followUpOn < SAMPLE_TODAY;
    case "sold": return l.status === "sold";
  }
}

export const getLeads = async (view: LeadView = "all") => leads.filter((l) => matchesView(l, view));
export const getLead = async (id: string) => leads.find((l) => l.id === id) ?? null;
export const getStaff = async () => staff;
export const getClients = async () => clients;
export const getBranches = async () => branches;
export const getIntegrations = async () => integrations;

export const branchName = (id: string | null) => branches.find((b) => b.id === id)?.name ?? "Not routed";
export const staffName = (id: string | null) => staff.find((s) => s.id === id)?.name ?? "Unassigned";
