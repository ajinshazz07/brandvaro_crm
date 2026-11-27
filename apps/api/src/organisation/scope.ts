import { BadRequestException, NotFoundException } from '@nestjs/common';
import type { AuthUser } from '../auth/decorators.js';

// Every query on client data goes through one of these. Role checks alone do
// not separate clients.

/** Filter for rows this user may see. A super admin may narrow it to one client. */
export function visibleTenant(user: AuthUser, requested?: string): { tenantId?: string } {
  if (user.role === 'SUPER_ADMIN') return requested ? { tenantId: requested } : {};
  // Never empty for other roles: the users_tenant_matches_role constraint.
  return { tenantId: user.tenantId! };
}

/** The client a new record belongs to. Only a super admin may choose it. */
export function targetTenant(user: AuthUser, requested?: string): string {
  if (user.role === 'SUPER_ADMIN') {
    if (!requested) throw new BadRequestException('tenantId is required');
    return requested;
  }
  // Same answer as for a client that does not exist, so nothing is revealed.
  if (requested && requested !== user.tenantId) throw new NotFoundException('Client not found');
  return user.tenantId!;
}
