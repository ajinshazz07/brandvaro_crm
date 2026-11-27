import argon2 from 'argon2';

export const MIN_PASSWORD_LENGTH = 12;

export const hashPassword = (password: string) => argon2.hash(password, { type: argon2.argon2id });

// Checked when no account matches, so that response time does not reveal which emails exist.
const dummy = hashPassword('no account has this password');

export async function verifyPassword(hash: string | undefined, password: string): Promise<boolean> {
  const matches = await argon2.verify(hash ?? (await dummy), password);
  return hash !== undefined && matches;
}
