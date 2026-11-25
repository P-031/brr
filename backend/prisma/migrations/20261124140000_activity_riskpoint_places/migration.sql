-- CreateTable
CREATE TABLE "PlotActivity" (
    "id" TEXT NOT NULL,
    "plotId" TEXT NOT NULL,
    "userId" TEXT,
    "payload" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "PlotActivity_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "RiskPoint" (
    "plotId" TEXT NOT NULL,
    "type" TEXT NOT NULL,
    "name" TEXT,
    "note" TEXT,
    "severity" INTEGER,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "RiskPoint_pkey" PRIMARY KEY ("plotId")
);

-- CreateIndex
CREATE INDEX "PlotActivity_plotId_createdAt_idx" ON "PlotActivity"("plotId", "createdAt");

-- AddForeignKey
ALTER TABLE "PlotActivity" ADD CONSTRAINT "PlotActivity_plotId_fkey" FOREIGN KEY ("plotId") REFERENCES "Plot"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "PlotActivity" ADD CONSTRAINT "PlotActivity_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "RiskPoint" ADD CONSTRAINT "RiskPoint_plotId_fkey" FOREIGN KEY ("plotId") REFERENCES "Plot"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- ตำบล/หมู่บ้านตาม seed-plots.ts LOCATIONS (เดิมมีแค่ ในเมือง 3 หมู่
-- ทำให้ dropdown ที่อยู่ไม่ตรงข้อมูลแปลงที่ seed ไว้)
INSERT INTO "Place" (province, district, subdistrict, village) VALUES
  ('บุรีรัมย์','ประโคนชัย','ประโคนชัย','บ้านโคก'),
  ('บุรีรัมย์','ประโคนชัย','ประโคนชัย','บ้านหนองบัว'),
  ('บุรีรัมย์','ประโคนชัย','ประโคนชัย','บ้านแดง'),
  ('บุรีรัมย์','ประโคนชัย','สี่เหลี่ยม','บ้านสี่เหลี่ยม'),
  ('บุรีรัมย์','ประโคนชัย','สี่เหลี่ยม','บ้านตาคง'),
  ('บุรีรัมย์','ประโคนชัย','ตะเคียน','บ้านตะเคียน'),
  ('บุรีรัมย์','ประโคนชัย','ตะเคียน','บ้านโนนเจริญ'),
  ('บุรีรัมย์','นางรอง','ทุ่งแสงทอง','บ้านทุ่งแสงทอง'),
  ('บุรีรัมย์','นางรอง','ทุ่งแสงทอง','บ้านหนองตาคง'),
  ('บุรีรัมย์','นางรอง','สะเดา','บ้านสะเดา'),
  ('บุรีรัมย์','นางรอง','สะเดา','บ้านโนนสะอาด'),
  ('บุรีรัมย์','ละหานทราย','ละหานทราย','บ้านละหานทราย'),
  ('บุรีรัมย์','ละหานทราย','ละหานทราย','บ้านดงมะไฟ')
ON CONFLICT DO NOTHING;
