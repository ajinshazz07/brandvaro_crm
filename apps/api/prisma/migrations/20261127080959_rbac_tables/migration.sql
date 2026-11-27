-- CreateEnum
CREATE TYPE "RoleScope" AS ENUM ('GLOBAL', 'TENANT', 'BRANCH', 'OWN');

-- CreateTable
CREATE TABLE "roles" (
    "key" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "scope" "RoleScope" NOT NULL,

    CONSTRAINT "roles_pkey" PRIMARY KEY ("key")
);

-- CreateTable
CREATE TABLE "permissions" (
    "key" TEXT NOT NULL,
    "description" TEXT NOT NULL,

    CONSTRAINT "permissions_pkey" PRIMARY KEY ("key")
);

-- CreateTable
CREATE TABLE "role_permissions" (
    "role_key" TEXT NOT NULL,
    "permission_key" TEXT NOT NULL,

    CONSTRAINT "role_permissions_pkey" PRIMARY KEY ("role_key","permission_key")
);

-- CreateTable
CREATE TABLE "user_roles" (
    "user_id" UUID NOT NULL,
    "role_key" TEXT NOT NULL,
    "tenant_id" UUID,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "user_roles_pkey" PRIMARY KEY ("user_id")
);

-- CreateTable
CREATE TABLE "user_branches" (
    "user_id" UUID NOT NULL,
    "branch_id" UUID NOT NULL,
    "tenant_id" UUID NOT NULL,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "user_branches_pkey" PRIMARY KEY ("user_id","branch_id")
);

-- CreateIndex
CREATE INDEX "user_roles_role_key_idx" ON "user_roles"("role_key");

-- CreateIndex
CREATE INDEX "user_branches_branch_id_idx" ON "user_branches"("branch_id");

-- AddForeignKey
ALTER TABLE "role_permissions" ADD CONSTRAINT "role_permissions_role_key_fkey" FOREIGN KEY ("role_key") REFERENCES "roles"("key") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "role_permissions" ADD CONSTRAINT "role_permissions_permission_key_fkey" FOREIGN KEY ("permission_key") REFERENCES "permissions"("key") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "user_roles" ADD CONSTRAINT "user_roles_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "user_roles" ADD CONSTRAINT "user_roles_tenant_user_fkey" FOREIGN KEY ("tenant_id", "user_id") REFERENCES "users"("tenant_id", "id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "user_roles" ADD CONSTRAINT "user_roles_role_key_fkey" FOREIGN KEY ("role_key") REFERENCES "roles"("key") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "user_branches" ADD CONSTRAINT "user_branches_tenant_id_user_id_fkey" FOREIGN KEY ("tenant_id", "user_id") REFERENCES "users"("tenant_id", "id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "user_branches" ADD CONSTRAINT "user_branches_tenant_id_branch_id_fkey" FOREIGN KEY ("tenant_id", "branch_id") REFERENCES "branches"("tenant_id", "id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- ---------------------------------------------------------------------------
-- Written by hand. See docs/superpowers/specs/2026-11-27-rbac-phase-1-2-design.md
-- ---------------------------------------------------------------------------

-- Only a super admin has no client, as on users.
ALTER TABLE "user_roles" ADD CONSTRAINT "user_roles_tenant_matches_role"
  CHECK (("role_key" = 'SUPER_ADMIN') = ("tenant_id" IS NULL));

-- Seed data. Must equal src/auth/permissions.ts; test/rbac.db-spec.ts checks it.
INSERT INTO "roles" ("key", "name", "scope") VALUES
  ('SUPER_ADMIN', 'Super admin', 'GLOBAL'),
  ('CLIENT_ADMIN', 'Client admin', 'TENANT'),
  ('MANAGER', 'Manager', 'BRANCH'),
  ('TELECALLER', 'Telecaller', 'OWN');

INSERT INTO "permissions" ("key", "description") VALUES
  ('client.view', 'See clients'),
  ('client.manage', 'Add, rename and deactivate clients'),
  ('branch.view', 'See branches'),
  ('branch.manage', 'Add, rename and deactivate branches'),
  ('user.view', 'See users'),
  ('user.create', 'Add users'),
  ('user.manage', 'Change users'' role, branch and status'),
  ('lead.view', 'See leads'),
  ('lead.create', 'Add leads'),
  ('lead.edit', 'Edit leads and record call outcomes'),
  ('lead.assign', 'Route and assign leads'),
  ('lead.claim', 'Take an unassigned lead'),
  ('lead.reopen', 'Reopen a sold or lost lead'),
  ('lead.delete', 'Delete leads'),
  ('reports.view', 'See dashboards and reports');

-- Super admin: everything except taking leads, which is a telecaller's action.
INSERT INTO "role_permissions" ("role_key", "permission_key")
  SELECT 'SUPER_ADMIN', "key" FROM "permissions" WHERE "key" <> 'lead.claim';

INSERT INTO "role_permissions" ("role_key", "permission_key") VALUES
  ('CLIENT_ADMIN', 'client.view'),
  ('CLIENT_ADMIN', 'branch.view'),
  ('CLIENT_ADMIN', 'branch.manage'),
  ('CLIENT_ADMIN', 'user.view'),
  ('CLIENT_ADMIN', 'user.create'),
  ('CLIENT_ADMIN', 'user.manage'),
  ('CLIENT_ADMIN', 'lead.view'),
  ('CLIENT_ADMIN', 'lead.create'),
  ('CLIENT_ADMIN', 'lead.edit'),
  ('CLIENT_ADMIN', 'lead.assign'),
  ('CLIENT_ADMIN', 'lead.reopen'),
  ('CLIENT_ADMIN', 'lead.delete'),
  ('CLIENT_ADMIN', 'reports.view'),
  ('MANAGER', 'branch.view'),
  ('MANAGER', 'user.view'),
  ('MANAGER', 'lead.view'),
  ('MANAGER', 'lead.create'),
  ('MANAGER', 'lead.edit'),
  ('MANAGER', 'lead.assign'),
  ('MANAGER', 'lead.reopen'),
  ('MANAGER', 'reports.view'),
  ('TELECALLER', 'lead.view'),
  ('TELECALLER', 'lead.create'),
  ('TELECALLER', 'lead.edit'),
  ('TELECALLER', 'lead.claim');

-- Backfill from the existing columns.
INSERT INTO "user_roles" ("user_id", "role_key", "tenant_id")
  SELECT "id", "role"::text, "tenant_id" FROM "users";

INSERT INTO "user_branches" ("user_id", "branch_id", "tenant_id")
  SELECT "id", "branch_id", "tenant_id" FROM "users" WHERE "branch_id" IS NOT NULL;

-- TEMPORARY, until the contract migration drops users.role and users.branch_id:
-- copies every change to those columns into user_roles and user_branches, in the
-- same transaction, whoever makes it (API, create-admin, tests, manual SQL).
-- Remove it before users can hold several branches, or it will reduce them to one.
CREATE FUNCTION "sync_user_access"() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO "user_roles" ("user_id", "role_key", "tenant_id")
    VALUES (NEW."id", NEW."role"::text, NEW."tenant_id")
    ON CONFLICT ("user_id") DO UPDATE SET "role_key" = EXCLUDED."role_key", "tenant_id" = EXCLUDED."tenant_id";
  DELETE FROM "user_branches" WHERE "user_id" = NEW."id" AND "branch_id" IS DISTINCT FROM NEW."branch_id";
  IF NEW."branch_id" IS NOT NULL THEN
    INSERT INTO "user_branches" ("user_id", "branch_id", "tenant_id")
      VALUES (NEW."id", NEW."branch_id", NEW."tenant_id")
      ON CONFLICT DO NOTHING;
  END IF;
  RETURN NULL;
END
$$;

CREATE TRIGGER "users_sync_access"
  AFTER INSERT OR UPDATE OF "role", "tenant_id", "branch_id" ON "users"
  FOR EACH ROW EXECUTE FUNCTION "sync_user_access"();
