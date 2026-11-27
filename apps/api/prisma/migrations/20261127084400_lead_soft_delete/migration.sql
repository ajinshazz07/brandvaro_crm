-- AlterTable
ALTER TABLE "leads" ADD COLUMN     "deleted_at" TIMESTAMPTZ(3),
ADD COLUMN     "deleted_by_id" UUID;

-- AddForeignKey
ALTER TABLE "leads" ADD CONSTRAINT "leads_deleted_by_id_fkey" FOREIGN KEY ("deleted_by_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- Written by hand. A lead is hidden by setting both, and restored by clearing both.
ALTER TABLE "leads" ADD CONSTRAINT "leads_deleted_together"
  CHECK (("deleted_at" IS NULL) = ("deleted_by_id" IS NULL));
