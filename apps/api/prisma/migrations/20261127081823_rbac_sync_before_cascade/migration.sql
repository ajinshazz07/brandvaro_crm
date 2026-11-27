-- Fire the user access sync before the foreign-key cascades on users.
--
-- PostgreSQL runs triggers for the same event in name order. The cascade
-- triggers behind user_roles_tenant_user_fkey and user_branches' composite key
-- are named "RI_ConstraintTrigger_...". Under the old name the cascade ran first:
-- promoting a user to super admin set user_roles.tenant_id to NULL while
-- role_key still held the old role, and the check constraint refused it.
-- An upper-case "A" sorts before "RI", so the sync now runs first and the
-- cascade finds nothing left to change. test/rbac.db-spec.ts pins this.
ALTER TRIGGER "users_sync_access" ON "users" RENAME TO "A_users_sync_access";
