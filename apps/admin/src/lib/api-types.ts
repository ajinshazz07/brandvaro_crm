// Shapes returned by the API. Keep in step with apps/api/src/organisation.

export type Role = "SUPER_ADMIN" | "CLIENT_ADMIN" | "MANAGER" | "TELECALLER";

export const ROLE_LABEL: Record<Role, string> = {
  SUPER_ADMIN: "Super admin",
  CLIENT_ADMIN: "Client admin",
  MANAGER: "Manager",
  TELECALLER: "Telecaller",
};

export type Me = { id: string; name: string; email: string; role: Role; tenantId: string | null; branchId: string | null };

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
