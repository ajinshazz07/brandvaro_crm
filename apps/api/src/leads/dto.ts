import { Type } from 'class-transformer';
import { IsEmail, IsIn, IsInt, IsISO8601, IsOptional, IsString, IsUUID, Max, MaxLength, Min, MinLength } from 'class-validator';
import { LowerCase, Trim } from '../common/transforms.js';

export const LEAD_VIEWS = ['all', 'needs-routing', 'new', 'due-today', 'missed', 'sold'] as const;
export type LeadView = (typeof LEAD_VIEWS)[number];

export const OUTCOMES = ['NOTE', 'FOLLOW_UP', 'SOLD', 'LOST'] as const;

export class LeadListQuery {
  @IsOptional() @IsIn(LEAD_VIEWS)
  view?: LeadView;

  @IsOptional() @IsUUID()
  tenantId?: string;

  /** Name or phone number. */
  @IsOptional() @Trim() @IsString() @MaxLength(100)
  q?: string;

  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(10_000)
  page?: number;
}

export class SummaryQuery {
  @IsOptional() @IsUUID()
  tenantId?: string;
}

export class CreateLeadDto {
  @IsOptional() @IsUUID()
  tenantId?: string;

  /** Left empty, the lead waits for routing. */
  @IsOptional() @IsUUID()
  branchId?: string;

  @IsOptional() @IsUUID()
  assigneeId?: string;

  @Trim() @IsString() @MinLength(1) @MaxLength(120)
  name: string;

  @IsString() @MaxLength(30)
  phone: string;

  @IsOptional() @LowerCase() @IsEmail() @MaxLength(254)
  email?: string;

  @IsOptional() @Trim() @IsString() @MaxLength(2000)
  note?: string;
}

export class UpdateLeadDto {
  @IsOptional() @Trim() @IsString() @MinLength(1) @MaxLength(120)
  name?: string;

  @IsOptional() @IsString() @MaxLength(30)
  phone?: string;

  @IsOptional() @LowerCase() @IsEmail() @MaxLength(254)
  email?: string;
}

/** Both omitted sends the lead back for routing. */
export class AssignLeadDto {
  @IsOptional() @IsUUID()
  branchId?: string;

  @IsOptional() @IsUUID()
  assigneeId?: string;
}

export class OutcomeDto {
  @IsIn(OUTCOMES, { message: `type must be one of ${OUTCOMES.join(', ')}` })
  type: (typeof OUTCOMES)[number];

  @IsOptional() @Trim() @IsString() @MaxLength(2000)
  note?: string;

  /** For FOLLOW_UP: when to call back, with its time zone. */
  @IsOptional() @IsISO8601({ strict: true })
  dueAt?: string;
}

export class ReopenDto {
  @IsOptional() @Trim() @IsString() @MaxLength(2000)
  note?: string;
}
