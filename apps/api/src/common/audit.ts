import type { AuthUser } from '../auth/decorators.js';
import type { Prisma } from '../generated/prisma/client.js';

/** Records a change. Call it inside the same transaction as the change. */
export function audit(
  tx: Prisma.TransactionClient,
  actor: AuthUser,
  action: string,
  target: { entity: string; id: string; tenantId: string | null },
  data?: Prisma.InputJsonObject,
) {
  return tx.auditLog.create({
    data: { actorId: actor.id, action, entity: target.entity, entityId: target.id, tenantId: target.tenantId, data },
  });
}

export const isUniqueViolation = (err: unknown) => (err as { code?: unknown } | null)?.code === 'P2002';
