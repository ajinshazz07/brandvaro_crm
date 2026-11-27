/** Users whose user_roles or user_branches rows do not match their users row. */
export const MISMATCHED_USERS = `
  SELECT u.id FROM users u LEFT JOIN user_roles r ON r.user_id = u.id
  WHERE r.user_id IS NULL OR r.role_key <> u.role::text OR r.tenant_id IS DISTINCT FROM u.tenant_id
     OR (SELECT array_agg(branch_id) FROM user_branches b WHERE b.user_id = u.id) IS DISTINCT FROM
        (CASE WHEN u.branch_id IS NULL THEN NULL ELSE ARRAY[u.branch_id] END)`;
