import { Transform } from 'class-transformer';

/** The fields of a validated DTO as a plain object, for Prisma and the audit log. */
export const plain = <T extends object>(dto: T): { [K in keyof T]: T[K] } => Object.assign({}, dto);

export const Trim = () => Transform(({ value }) => (typeof value === 'string' ? value.trim() : value));
export const LowerCase = () =>
  Transform(({ value }) => (typeof value === 'string' ? value.trim().toLowerCase() : value));
