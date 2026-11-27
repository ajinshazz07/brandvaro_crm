// Shapes returned by the API. Keep in step with apps/api/src/organisation.

export type Role = "SUPER_ADMIN" | "CLIENT_ADMIN" | "MANAGER" | "TELECALLER";

export const ROLE_LABEL: Record<Role, string> = {
  SUPER_ADMIN: "Super admin",
  CLIENT_ADMIN: "Client admin",
  MANAGER: "Manager",
  TELECALLER: "Telecaller",
};

export type Me = {
  id: string;
  name: string;
  email: string;
  role: Role;
  tenantId: string | null;
  branchId: string | null;
  branchIds: string[];
  /** What the API allows. Hiding controls is a convenience; the API still decides. */
  permissions: string[];
  /** Holding a temporary password. */
  mustChangePassword: boolean;
};

export type ApiTenant = {
  id: string;
  name: string;
  timeZone: string;
  isActive: boolean;
  _count: { branches: number; users: number };
};

export type ApiBranch = {
  id: string;
  tenantId: string;
  name: string;
  isActive: boolean;
  tenant: { name: string };
  _count: { users: number };
};

export type ApiUser = {
  id: string;
  name: string;
  email: string;
  role: Role;
  tenantId: string | null;
  branchId: string | null;
  isActive: boolean;
  tenant: { name: string } | null;
  branch: { name: string } | null;
};

export type LeadStatus = "NEW" | "ASSIGNED" | "FOLLOW_UP" | "SOLD" | "LOST";

export const STATUS_LABEL: Record<LeadStatus, string> = {
  NEW: "New",
  ASSIGNED: "Assigned",
  FOLLOW_UP: "Follow-up",
  SOLD: "Sold",
  LOST: "Lost",
};

export type LeadView = "all" | "needs-routing" | "new" | "due-today" | "missed" | "sold";

export const VIEWS: { id: LeadView; label: string; adminsOnly?: boolean }[] = [
  { id: "all", label: "All leads" },
  { id: "needs-routing", label: "Needs routing", adminsOnly: true },
  { id: "new", label: "New" },
  { id: "due-today", label: "Due today" },
  { id: "missed", label: "Missed follow-ups" },
  { id: "sold", label: "Sold" },
];

export const viewsFor = (role: Role) => VIEWS.filter((v) => !v.adminsOnly || role === "SUPER_ADMIN" || role === "CLIENT_ADMIN");

export type ApiLead = {
  id: string;
  name: string;
  phone: string;
  email: string | null;
  source: "MANUAL" | "META";
  status: LeadStatus;
  createdAt: string;
  tenantId: string;
  branchId: string | null;
  assigneeId: string | null;
  tenant: { name: string; timeZone: string };
  branch: { name: string } | null;
  assignee: { name: string } | null;
  followUps: { dueAt: string }[];
};

export type ApiActivity = {
  id: string;
  type: string;
  note: string | null;
  data: Record<string, unknown> | null;
  createdAt: string;
  actor: { name: string } | null;
};

export type ApiLeadDetail = ApiLead & { activities: ApiActivity[] };

export type LeadPage = { leads: ApiLead[]; total: number; page: number; pageSize: number };

export type ApiRoles = {
  roles: { key: Role; name: string; scope: "GLOBAL" | "TENANT" | "BRANCH" | "OWN"; permissions: string[] }[];
  permissions: { key: string; description: string }[];
};
