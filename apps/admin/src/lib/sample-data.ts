// SAMPLE DATA. All people, companies and numbers are fictional.
import type { Branch, Client, Integration, Lead, Staff } from "./types";

/** Fixed "today" so the sample follow-ups always look the same. */
export const SAMPLE_TODAY = "2026-11-26";

export const clients: Client[] = [
  { id: "c1", name: "Sample Motors" },
  { id: "c2", name: "Demo Realty" },
];

export const branches: Branch[] = [
  { id: "b1", clientId: "c1", name: "Kochi" },
  { id: "b2", clientId: "c1", name: "Thrissur" },
  { id: "b3", clientId: "c2", name: "Bengaluru" },
];

export const staff: Staff[] = [
  { id: "s1", name: "Asha Thomas", role: "Telecaller", branchId: "b1" },
  { id: "s2", name: "Nikhil Varma", role: "Telecaller", branchId: "b2" },
  { id: "s3", name: "Priya Nair", role: "Head telecaller", branchId: "b1" },
  { id: "s4", name: "Imran Ali", role: "Telecaller", branchId: "b3" },
  { id: "s5", name: "Deepa Menon", role: "Admin", branchId: "b3" },
];

const lead = (
  n: number,
  name: string,
  source: Lead["source"],
  branchId: string | null,
  assigneeId: string | null,
  status: Lead["status"],
  createdOn: string,
  followUpOn: string | null,
): Lead => ({
  id: `L-${1000 + n}`,
  name,
  phone: `+91 90000 ${String(n).padStart(5, "0")}`,
  source,
  branchId,
  assigneeId,
  status,
  createdOn,
  followUpOn,
  activity: [
    { on: createdOn, text: `Lead received (${source})` },
    ...(assigneeId ? [{ on: createdOn, text: "Assigned to a telecaller" }] : []),
    ...(followUpOn ? [{ on: createdOn, text: `Follow-up set for ${followUpOn}` }] : []),
    ...(status === "sold" || status === "lost" ? [{ on: createdOn, text: `Marked ${status}` }] : []),
  ],
});

export const leads: Lead[] = [
  lead(12, "Arun Kumar", "Meta", null, null, "new", "2026-11-26", null),
  lead(11, "Sara George", "Meta", "b1", null, "new", "2026-11-26", null),
  lead(10, "Vivek Rao", "Meta", "b3", null, "new", "2026-11-26", null),
  lead(9, "Neethu Das", "Manual", "b1", "s1", "follow-up", "2026-11-25", "2026-11-26"),
  lead(8, "John Mathew", "Meta", "b2", "s2", "follow-up", "2026-11-24", "2026-11-26"),
  lead(7, "Kavya Shetty", "Meta", "b3", "s4", "follow-up", "2026-11-23", "2026-11-25"),
  lead(6, "Manoj Pillai", "Meta", "b1", "s1", "follow-up", "2026-11-22", "2026-11-24"),
  lead(5, "Ritu Shah", "Manual", "b2", "s2", "assigned", "2026-11-25", null),
  lead(4, "Faizal Rahman", "Meta", "b1", "s3", "sold", "2026-11-20", null),
  lead(3, "Anu Joseph", "Meta", "b3", "s4", "sold", "2026-11-19", null),
  lead(2, "Suresh Babu", "Meta", "b1", "s1", "lost", "2026-11-18", null),
  lead(1, "Divya Menon", "Manual", null, null, "new", "2026-11-17", null),
];

export const integrations: Integration[] = [
  { name: "Meta lead ads", purpose: "Brings in new leads", connected: false },
  { name: "Pabbly", purpose: "Forwards and maps lead fields", connected: false },
  { name: "Firebase Cloud Messaging", purpose: "Push notifications to phones", connected: false },
];
