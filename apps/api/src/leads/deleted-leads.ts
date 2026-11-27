// Restoring deleted leads is done on request, by a developer or super admin,
// with the commands in src/cli (npm run deleted-leads, npm run restore-lead).
import type { PrismaClient } from '../generated/prisma/client.js';

export type DeletedLead = {
  id: string;
  name: string;
  phone: string;
  client: string;
  deletedAt: Date;
  /** Email of whoever deleted it. */
  deletedBy: string;
};

/** Newest first. `client` matches part of the client's name, ignoring case. */
export async function listDeletedLeads(
  db: PrismaClient,
  options: { client?: string; limit?: number } = {},
): Promise<DeletedLead[]> {
  const rows = await db.lead.findMany({
    where: {
      deletedAt: { not: null },
      ...(options.client ? { tenant: { name: { contains: options.client, mode: 'insensitive' } } } : {}),
    },
    select: {
      id: true,
      name: true,
      phone: true,
      deletedAt: true,
      tenant: { select: { name: true } },
      deletedBy: { select: { email: true } },
    },
    orderBy: [{ deletedAt: 'desc' }, { id: 'desc' }],
    take: options.limit ?? 50,
  });
  return rows.map((r) => ({
    id: r.id,
    name: r.name,
    phone: r.phone,
    client: r.tenant.name,
    deletedAt: r.deletedAt!,
    deletedBy: r.deletedBy?.email ?? '',
  }));
}

/** Brings a deleted lead back as it was, open follow-up included. Recorded with no actor ("System"). */
export async function restoreLead(db: PrismaClient, leadId: string): Promise<{ id: string; name: string }> {
  return db.$transaction(async (tx) => {
    const lead = await tx.lead.findFirst({ where: { id: leadId, deletedAt: { not: null } }, select: { id: true, name: true, tenantId: true } });
    const { count } = lead
      ? await tx.lead.updateMany({ where: { id: leadId, deletedAt: { not: null } }, data: { deletedAt: null, deletedById: null } })
      : { count: 0 };
    if (!lead || count === 0) throw new Error('Lead not found or not deleted');
    await tx.leadActivity.create({
      data: { tenantId: lead.tenantId, leadId, actorId: null, type: 'RESTORED', note: 'Restored on request' },
    });
    await tx.auditLog.create({
      data: { action: 'lead.restore', entity: 'lead', entityId: leadId, tenantId: lead.tenantId, actorId: null, data: { name: lead.name } },
    });
    return { id: lead.id, name: lead.name };
  });
}
