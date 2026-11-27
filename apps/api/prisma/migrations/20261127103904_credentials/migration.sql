-- AlterTable
ALTER TABLE "users" ADD COLUMN     "credentials_changed_at" TIMESTAMPTZ(3),
ADD COLUMN     "must_change_password" BOOLEAN NOT NULL DEFAULT false;

-- Written by hand. Must equal src/auth/permissions.ts.
INSERT INTO "permissions" ("key", "description") VALUES ('user.credentials', 'Change users'' username and password');
INSERT INTO "role_permissions" ("role_key", "permission_key") VALUES ('SUPER_ADMIN', 'user.credentials');
