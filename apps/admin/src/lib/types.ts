// Placeholder shapes. Real fields, statuses and roles come from the review of the
// existing application, so treat every list here as provisional.

export const LEAD_STATUSES = ["new", "assigned", "follow-up", "sold", "lost"] as const;
export type LeadStatus = (typeof LEAD_STATUSES)[number];

export type Lead = {
  id: string;
  name: string;
  phone: string;
  source: "Meta" | "Manual";
  branchId: string | null; // null = needs routing
  assigneeId: string | null;
  status: LeadStatus;
  createdOn: string; // YYYY-MM-DD
  followUpOn: string | null;
  activity: { on: string; text: string }[];
};

export type Client = { id: string; name: string };
export type Branch = { id: string; clientId: string; name: string };
export type Staff = { id: string; name: string; role: "Telecaller" | "Head telecaller" | "Admin"; branchId: string };
export type Integration = { name: string; purpose: string; connected: boolean };
