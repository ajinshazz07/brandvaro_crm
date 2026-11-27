import {
  IsBoolean,
  IsEmail,
  IsIn,
  IsOptional,
  IsString,
  IsTimeZone,
  IsUUID,
  MaxLength,
  MinLength,
} from 'class-validator';
import { MIN_PASSWORD_LENGTH } from '../auth/password.js';
import { LowerCase, Trim } from '../common/transforms.js';

// Not Intl.supportedValuesOf: it lists Asia/Calcutta but not Asia/Kolkata.
const timeZoneMessage = { message: 'timeZone must be a time zone such as Asia/Kolkata' };

/** Super admins are created only with the create-admin command. */
export const ASSIGNABLE_ROLES = ['CLIENT_ADMIN', 'MANAGER', 'TELECALLER'] as const;
type AssignableRole = (typeof ASSIGNABLE_ROLES)[number];
const roleMessage = { message: `role must be one of ${ASSIGNABLE_ROLES.join(', ')}` };

export class CreateTenantDto {
  @Trim() @IsString() @MinLength(1) @MaxLength(120)
  name: string;

  @IsOptional() @IsTimeZone(timeZoneMessage)
  timeZone?: string;
}

export class UpdateTenantDto {
  @IsOptional() @Trim() @IsString() @MinLength(1) @MaxLength(120)
  name?: string;

  @IsOptional() @IsTimeZone(timeZoneMessage)
  timeZone?: string;

  @IsOptional() @IsBoolean()
  isActive?: boolean;
}

export class CreateBranchDto {
  @IsOptional() @IsUUID()
  tenantId?: string;

  @Trim() @IsString() @MinLength(1) @MaxLength(120)
  name: string;
}

export class UpdateBranchDto {
  @IsOptional() @Trim() @IsString() @MinLength(1) @MaxLength(120)
  name?: string;

  @IsOptional() @IsBoolean()
  isActive?: boolean;
}

export class CreateUserDto {
  @IsOptional() @IsUUID()
  tenantId?: string;

  @IsOptional() @IsUUID()
  branchId?: string;

  @Trim() @IsString() @MinLength(1) @MaxLength(120)
  name: string;

  @LowerCase() @IsEmail() @MaxLength(254)
  email: string;

  @IsString() @MinLength(MIN_PASSWORD_LENGTH) @MaxLength(200)
  password: string;

  @IsIn(ASSIGNABLE_ROLES, roleMessage)
  role: AssignableRole;
}

export class UpdateUserDto {
  /** null removes the branch, for a client admin. */
  @IsOptional() @IsUUID()
  branchId?: string | null;

  @IsOptional() @Trim() @IsString() @MinLength(1) @MaxLength(120)
  name?: string;

  @IsOptional() @IsIn(ASSIGNABLE_ROLES, roleMessage)
  role?: AssignableRole;

  @IsOptional() @IsBoolean()
  isActive?: boolean;
}

export class CredentialsDto {
  /** The admin's own password, to confirm it is them. */
  @IsString() @MinLength(1) @MaxLength(200)
  yourPassword: string;

  @IsOptional() @LowerCase() @IsEmail() @MaxLength(254)
  email?: string;

  @IsOptional() @IsString() @MinLength(MIN_PASSWORD_LENGTH) @MaxLength(200)
  temporaryPassword?: string;
}

export class ListQuery {
  @IsOptional() @IsUUID()
  tenantId?: string;

  @IsOptional() @IsUUID()
  branchId?: string;
}
