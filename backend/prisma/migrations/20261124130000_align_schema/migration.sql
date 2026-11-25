-- AlterEnum
BEGIN;
CREATE TYPE "TaskKind_new" AS ENUM ('PLANT', 'FERTILIZE', 'SPRAY', 'HARVEST');
ALTER TABLE "FieldTask" ALTER COLUMN "kind" TYPE "TaskKind_new" USING ("kind"::text::"TaskKind_new");
ALTER TYPE "TaskKind" RENAME TO "TaskKind_old";
ALTER TYPE "TaskKind_new" RENAME TO "TaskKind";
DROP TYPE "public"."TaskKind_old";
COMMIT;

-- DropForeignKey
ALTER TABLE "PlotRequest" DROP CONSTRAINT "PlotRequest_userId_fkey";

-- AlterTable
ALTER TABLE "Plot" DROP COLUMN "productionYear";

-- AlterTable
ALTER TABLE "PlotRequest" DROP COLUMN "payload",
DROP COLUMN "status",
DROP COLUMN "userId",
ADD COLUMN     "value" TEXT NOT NULL;
