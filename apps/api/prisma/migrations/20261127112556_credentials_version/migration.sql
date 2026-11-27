/*
  Warnings:

  - You are about to drop the column `credentials_changed_at` on the `users` table. All the data in the column will be lost.

*/
-- AlterTable
ALTER TABLE "refresh_tokens" ADD COLUMN     "credentials_version" INTEGER NOT NULL DEFAULT 0;

-- AlterTable
ALTER TABLE "users" DROP COLUMN "credentials_changed_at",
ADD COLUMN     "credentials_version" INTEGER NOT NULL DEFAULT 0;
