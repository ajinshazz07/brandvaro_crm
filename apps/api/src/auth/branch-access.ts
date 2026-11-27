import { BadRequestException } from '@nestjs/common';
import type { Prisma } from '../generated/prisma/client.js';
import type { AuthContext } from './decorators.js';
import { ROLE_SCOPE } from './permissions.js';

/** One message for every refusal, so another client's branch is not revealed. */
export const BRANCH_REFUSED = 'Branch not found, or not one you can use';

/**
 * May this user put something in this branch of this client? Used wherever a
 * request names a branch. 400, not 404: the branch is request input, not the
 * resource the request addresses.
 */
export async function assertBranchAccess(
  db: Pick<Prisma.TransactionClient, 'branch'>,
  user: AuthContext,
  tenantId: string,
  branchId: string,
): Promise<{ id: string; name: string }> {
  const refused = () => new BadRequestException(BRANCH_REFUSED);
  if (user.role !== 'SUPER_ADMIN' && user.tenantId !== tenantId) throw refused();
  const scope = ROLE_SCOPE[user.role];
  if ((scope === 'BRANCH' || scope === 'OWN') && !user.branchIds.includes(branchId)) throw refused();
  const branch = await db.branch.findFirst({
    where: { id: branchId, tenantId, isActive: true },
    select: { id: true, name: true },
  });
  if (!branch) throw refused();
  return branch;
}
