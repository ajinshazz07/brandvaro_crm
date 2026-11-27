import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { assertBranchAccess } from '../auth/branch-access.js';
import type { AuthUser } from '../auth/decorators.js';
import { audit, isUniqueViolation } from '../common/audit.js';
import { dayBounds } from '../common/time.js';
import { plain } from '../common/transforms.js';
import { DatabaseService } from '../database/database.service.js';
import type { Prisma } from '../generated/prisma/client.js';
import type { LeadStatus } from '../generated/prisma/enums.js';
import { targetTenant } from '../organisation/scope.js';
import {
  type AssignLeadDto,
  type CreateLeadDto,
  LEAD_VIEWS,
  type LeadListQuery,
  type LeadView,
  type OutcomeDto,
  type ReopenDto,
  type UpdateLeadDto,
} from './dto.js';
import { normalizePhone } from './phone.js';

export const PAGE_SIZE = 50;

const listFields = {
  id: true,
  name: true,
  phone: true,
  email: true,
  source: true,
  status: true,
  createdAt: true,
  tenantId: true,
  branchId: true,
  assigneeId: true,
  tenant: { select: { name: true, timeZone: true } },
  branch: { select: { name: true } },
  assignee: { select: { name: true } },
  followUps: { where: { completedAt: null }, select: { dueAt: true }, take: 1 },
} as const;

const detailFields = {
  ...listFields,
  activities: {
    orderBy: { createdAt: 'desc' },
    take: 200,
    select: { id: true, type: true, note: true, data: true, createdAt: true, actor: { select: { name: true } } },
  },
} as const;

type Lead = Prisma.LeadGetPayload<{ select: typeof listFields }>;
type Tx = Prisma.TransactionClient;

const CLOSED: LeadStatus[] = ['SOLD', 'LOST'];
const changedMeanwhile = () => new ConflictException('This lead changed meanwhile. Reload and try again.');

/**
 * Which leads a user may see. Telecallers see their own leads and the unassigned
 * ones in their branch, which they may claim.
 */
export function leadScope(user: AuthUser, tenantId?: string): Prisma.LeadWhereInput {
  // Deleted leads are hidden from everyone, everywhere this filter is used.
  const live = { deletedAt: null };
  switch (user.role) {
    case 'SUPER_ADMIN':
      return tenantId ? { ...live, tenantId } : live;
    case 'CLIENT_ADMIN':
      return { ...live, tenantId: user.tenantId! };
    case 'MANAGER':
      return { ...live, tenantId: user.tenantId!, branchId: { in: user.branchIds } };
    case 'TELECALLER':
      return {
        ...live,
        tenantId: user.tenantId!,
        branchId: { in: user.branchIds },
        OR: [{ assigneeId: user.id }, { assigneeId: null }],
      };
  }
}

@Injectable()
export class LeadsService {
  constructor(private readonly db: DatabaseService) {}

  async list(user: AuthUser, query: LeadListQuery) {
    const page = query.page ?? 1;
    const where = { AND: [leadScope(user, query.tenantId), await this.viewFilter(user, query.view ?? 'all', query.tenantId), search(query.q)] };
    const [leads, total] = await Promise.all([
      this.db.lead.findMany({ where, select: listFields, orderBy: { createdAt: 'desc' }, skip: (page - 1) * PAGE_SIZE, take: PAGE_SIZE }),
      this.db.lead.count({ where }),
    ]);
    return { leads, total, page, pageSize: PAGE_SIZE };
  }

  /** The dashboard numbers. Each uses the same filter as its list, so they cannot disagree. */
  async summary(user: AuthUser, tenantId?: string) {
    const counts = await Promise.all(
      LEAD_VIEWS.map(async (view) => {
        const where = { AND: [leadScope(user, tenantId), await this.viewFilter(user, view, tenantId)] };
        return [view, await this.db.lead.count({ where })] as const;
      }),
    );
    return Object.fromEntries(counts) as Record<LeadView, number>;
  }

  async get(user: AuthUser, id: string) {
    const lead = await this.db.lead.findFirst({ where: { AND: [{ id }, leadScope(user)] }, select: detailFields });
    if (!lead) throw new NotFoundException('Lead not found');
    return lead;
  }

  async create(user: AuthUser, dto: CreateLeadDto) {
    const tenantId = targetTenant(user, dto.tenantId);
    let branchId = dto.branchId ?? null;
    let assigneeId = dto.assigneeId ?? null;

    // Which branches they may name is checked by assertBranchAccess in checkPlacement.
    if (user.role === 'TELECALLER') {
      if (assigneeId && assigneeId !== user.id) throw new BadRequestException('Telecallers can only add leads for themselves');
      branchId ??= user.branchId;
      assigneeId = user.id;
    } else if (user.role === 'MANAGER') {
      branchId ??= user.branchId;
    } else if (!(await this.db.tenant.findUnique({ where: { id: tenantId }, select: { id: true } }))) {
      throw new NotFoundException('Client not found');
    }

    const placement = await this.checkPlacement(user, tenantId, branchId, assigneeId);
    const phone = phoneOrFail(dto.phone);
    // Flagged, not refused: the same person can be a genuine new enquiry.
    const duplicates = await this.db.lead.findMany({
      where: { tenantId, phone, deletedAt: null },
      select: { id: true, name: true, status: true },
      orderBy: { createdAt: 'desc' },
      take: 5,
    });

    const id = await this.db.$transaction(async (tx) => {
      const lead = await tx.lead.create({
        data: { tenantId, branchId, assigneeId, phone, name: dto.name, email: dto.email, source: 'MANUAL', status: assigneeId ? 'ASSIGNED' : 'NEW' },
      });
      const log = (type: string, extra: { note?: string; data?: Prisma.InputJsonObject } = {}) =>
        tx.leadActivity.create({ data: { tenantId, leadId: lead.id, actorId: user.id, type, ...extra } });
      await log('CREATED', { note: dto.note || undefined });
      if (assigneeId) await log('ASSIGNED', { data: placement });
      if (duplicates.length) {
        await log('DUPLICATE', { data: { leads: duplicates.map((d) => ({ id: d.id, name: d.name })) } });
      }
      return lead.id;
    });
    return { lead: await this.get(user, id), duplicates };
  }

  async update(user: AuthUser, id: string, dto: UpdateLeadDto) {
    const lead = await this.get(user, id);
    this.mustWork(user, lead);
    const data = { ...plain(dto), ...(dto.phone !== undefined ? { phone: phoneOrFail(dto.phone) } : {}) };
    await this.db.$transaction([
      this.db.lead.update({ where: { id }, data }),
      this.db.leadActivity.create({
        data: { tenantId: lead.tenantId, leadId: id, actorId: user.id, type: 'EDITED', data: { fields: Object.keys(dto) } },
      }),
    ]);
    return this.get(user, id);
  }

  /** Managers, admins. Moving a lead between branches is for admins. */
  async assign(user: AuthUser, id: string, dto: AssignLeadDto) {
    const lead = await this.get(user, id);
    if (CLOSED.includes(lead.status)) throw new ConflictException('Reopen the lead before reassigning it');

    let branchId = dto.branchId ?? null;
    const assigneeId = dto.assigneeId ?? null;
    // Managers keep it in a branch of theirs; leaving it out means their own.
    if (user.role === 'MANAGER') branchId ??= user.branchId;
    const placement = await this.checkPlacement(user, lead.tenantId, branchId, assigneeId);
    const status: LeadStatus = !assigneeId ? 'NEW' : lead.status === 'NEW' ? 'ASSIGNED' : lead.status;

    await this.db.$transaction(async (tx) => {
      await guardedUpdate(tx, lead, { branchId, assigneeId, status });
      if (!assigneeId) await closeFollowUps(tx, id, 'UNASSIGNED');
      else if (assigneeId !== lead.assigneeId) {
        await tx.followUp.updateMany({ where: { leadId: id, completedAt: null }, data: { assigneeId } });
      }
      await tx.leadActivity.create({ data: { tenantId: lead.tenantId, leadId: id, actorId: user.id, type: 'ASSIGNED', data: placement } });
    });
    return this.get(user, id);
  }

  /** A telecaller takes an unassigned lead in their branch. First one wins. */
  async claim(user: AuthUser, id: string) {
    const claimed = await this.db.$transaction(async (tx) => {
      const { count } = await tx.lead.updateMany({
        where: { id, tenantId: user.tenantId!, branchId: { in: user.branchIds }, assigneeId: null, status: 'NEW', deletedAt: null },
        data: { assigneeId: user.id, status: 'ASSIGNED' },
      });
      if (count) await tx.leadActivity.create({ data: { tenantId: user.tenantId!, leadId: id, actorId: user.id, type: 'CLAIMED' } });
      return count > 0;
    });
    if (!claimed) {
      // In their branch but taken: say so. Anywhere else: as if it did not exist.
      const inBranch = await this.db.lead.count({
        where: { id, tenantId: user.tenantId!, branchId: { in: user.branchIds }, deletedAt: null },
      });
      if (!inBranch) throw new NotFoundException('Lead not found');
      throw new ConflictException('This lead is no longer available');
    }
    return this.get(user, id);
  }

  /** Records a call: a note, the next follow-up, a sale or a loss. */
  async outcome(user: AuthUser, id: string, dto: OutcomeDto) {
    const lead = await this.get(user, id);
    this.mustWork(user, lead);
    const note = dto.note || undefined;
    const log = (tx: Tx, data?: Prisma.InputJsonObject) =>
      tx.leadActivity.create({ data: { tenantId: lead.tenantId, leadId: id, actorId: user.id, type: dto.type, note, data } });

    if (dto.type === 'NOTE') {
      if (!note) throw new BadRequestException('Write the note');
      await this.db.$transaction((tx) => log(tx));
      return this.get(user, id);
    }

    if (CLOSED.includes(lead.status)) throw new ConflictException('Reopen the lead first');
    if (!lead.assigneeId) throw new ConflictException('Assign the lead first');
    if (dto.type === 'LOST' && !note) throw new BadRequestException('Give the reason the lead was lost');

    let dueAt: Date | undefined;
    if (dto.type === 'FOLLOW_UP') {
      if (!dto.dueAt) throw new BadRequestException('Choose when to follow up');
      dueAt = new Date(dto.dueAt);
      const now = Date.now();
      if (dueAt.getTime() < now - 5 * 60_000 || dueAt.getTime() > now + 366 * 86_400_000) {
        throw new BadRequestException('The follow-up must be within the next year');
      }
    }

    const status: LeadStatus = dto.type === 'FOLLOW_UP' ? 'FOLLOW_UP' : dto.type;
    try {
      await this.db.$transaction(async (tx) => {
        await guardedUpdate(tx, lead, { status });
        await closeFollowUps(tx, id, dto.type);
        if (dueAt) {
          await tx.followUp.create({ data: { tenantId: lead.tenantId, leadId: id, assigneeId: lead.assigneeId!, dueAt } });
        }
        await log(tx, dueAt ? { dueAt: dueAt.toISOString() } : undefined);
      });
    } catch (err) {
      // Two follow-ups saved at the same moment: the one-open-follow-up index stops the second.
      throw isUniqueViolation(err) ? changedMeanwhile() : err;
    }
    return this.get(user, id);
  }

  /**
   * Hides the lead from everyone; nothing is removed. Restored on request with
   * `npm run restore-lead`. A second delete, or a race, answers 404.
   */
  async delete(user: AuthUser, id: string) {
    const lead = await this.get(user, id);
    const deleted = await this.db.$transaction(async (tx) => {
      const { count } = await tx.lead.updateMany({
        where: { id, deletedAt: null },
        data: { deletedAt: new Date(), deletedById: user.id },
      });
      if (count === 0) return false;
      await tx.leadActivity.create({ data: { tenantId: lead.tenantId, leadId: id, actorId: user.id, type: 'DELETED' } });
      await audit(tx, user, 'lead.delete', { entity: 'lead', id, tenantId: lead.tenantId }, { name: lead.name });
      return true;
    });
    if (!deleted) throw new NotFoundException('Lead not found');
  }

  /** Managers and admins only, so a closed sale cannot be quietly undone. */
  async reopen(user: AuthUser, id: string, dto: ReopenDto) {
    const lead = await this.get(user, id);
    if (!CLOSED.includes(lead.status)) throw new ConflictException('Only sold or lost leads can be reopened');
    await this.db.$transaction(async (tx) => {
      await guardedUpdate(tx, lead, { status: lead.assigneeId ? 'ASSIGNED' : 'NEW' });
      await tx.leadActivity.create({
        data: { tenantId: lead.tenantId, leadId: id, actorId: user.id, type: 'REOPENED', note: dto.note || undefined },
      });
    });
    return this.get(user, id);
  }

  /** A telecaller may only work leads assigned to them. */
  private mustWork(user: AuthUser, lead: Lead) {
    if (user.role === 'TELECALLER' && lead.assigneeId !== user.id) {
      throw new ForbiddenException('Take this lead before working on it');
    }
  }

  /** Checks a branch and assignee belong together and to the client. Returns their names for the timeline. */
  private async checkPlacement(user: AuthUser, tenantId: string, branchId: string | null, assigneeId: string | null) {
    if (assigneeId && !branchId) throw new BadRequestException('Choose a branch before an assignee');
    let branch: string | null = null;
    let assignee: string | null = null;
    if (branchId) {
      branch = (await assertBranchAccess(this.db, user, tenantId, branchId)).name;
    }
    if (assigneeId) {
      const found = await this.db.user.findFirst({
        where: { id: assigneeId, tenantId, branchId: branchId!, isActive: true, role: { in: ['TELECALLER', 'MANAGER'] } },
        select: { name: true },
      });
      if (!found) throw new BadRequestException('The assignee must be an active telecaller or manager in that branch');
      assignee = found.name;
    }
    return { branch, assignee };
  }

  private async viewFilter(user: AuthUser, view: LeadView, tenantId?: string): Promise<Prisma.LeadWhereInput> {
    switch (view) {
      case 'all':
        return {};
      case 'needs-routing':
        return { branchId: null };
      case 'new':
        return { status: 'NEW' };
      case 'sold':
        return { status: 'SOLD' };
      case 'due-today':
      case 'missed': {
        // "Today" is each client's own day.
        const scope = user.role === 'SUPER_ADMIN' ? (tenantId ? { id: tenantId } : {}) : { id: user.tenantId! };
        const tenants = await this.db.tenant.findMany({ where: scope, select: { id: true, timeZone: true } });
        return {
          OR: tenants.map((t) => {
            const { start, end } = dayBounds(t.timeZone);
            const dueAt = view === 'missed' ? { lt: start } : { gte: start, lt: end };
            return { tenantId: t.id, followUps: { some: { completedAt: null, dueAt } } };
          }),
        };
      }
    }
  }
}

function search(q?: string): Prisma.LeadWhereInput {
  if (!q) return {};
  const digits = q.replace(/[^\d]/g, '');
  return {
    OR: [
      { name: { contains: q, mode: 'insensitive' } },
      ...(digits.length >= 3 ? [{ phone: { contains: digits } }] : []),
    ],
  };
}

function phoneOrFail(input: string) {
  const phone = normalizePhone(input);
  if (!phone) throw new BadRequestException('Enter the phone number with its country code, e.g. +91 90000 00001');
  return phone;
}

/** Applies the change only if nobody else changed the lead since it was read. */
async function guardedUpdate(tx: Tx, lead: Lead, data: Prisma.LeadUncheckedUpdateManyInput) {
  const { count } = await tx.lead.updateMany({
    where: { id: lead.id, status: lead.status, assigneeId: lead.assigneeId, branchId: lead.branchId, deletedAt: null },
    data,
  });
  if (count === 0) throw changedMeanwhile();
}

function closeFollowUps(tx: Tx, leadId: string, outcome: string) {
  return tx.followUp.updateMany({ where: { leadId, completedAt: null }, data: { completedAt: new Date(), outcome } });
}
