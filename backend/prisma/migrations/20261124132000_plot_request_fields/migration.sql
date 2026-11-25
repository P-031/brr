-- AlterTable
ALTER TABLE "PlotRequest" ADD COLUMN     "payload" JSONB,
ADD COLUMN     "status" TEXT NOT NULL DEFAULT 'รออนุมัติ',
ADD COLUMN     "userId" TEXT;

-- AddForeignKey
ALTER TABLE "PlotRequest" ADD CONSTRAINT "PlotRequest_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE SET NULL ON UPDATE CASCADE;
