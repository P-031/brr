-- AlterTable
ALTER TABLE "Plot" ADD COLUMN     "harvestGroup" TEXT,
ADD COLUMN     "maintainGroup" TEXT;

-- Backfill กลุ่มจากชื่อกลุ่มเดิม (caneGroup)
UPDATE "Plot" SET "maintainGroup" = "caneGroup" WHERE "caneGroup" LIKE '%บำรุง%';
UPDATE "Plot" SET "harvestGroup" = "caneGroup" WHERE "caneGroup" LIKE '%ตัด%';
UPDATE "Plot" SET "groupKind" = 'harvest' WHERE "caneGroup" LIKE '%ตัด%';
UPDATE "Plot" SET "groupKind" = 'maintain' WHERE "caneGroup" LIKE '%บำรุง%';

-- Option data — แอปเช็ก label 'แก้ไขประเภทอ้อย' ไม่ใช่ 'แก้ประเภทอ้อย'
DELETE FROM "FromOption" WHERE "group" = 'plotRequestTypes' AND "label" = 'แก้ประเภทอ้อย';
INSERT INTO "FromOption" ("group", "label", "sort") VALUES
('plotRequestTypes', 'แก้ไขประเภทอ้อย', 3),
('plotRequestTypes', 'แก้ไขชาวไร', 4),
('plotRequestTypes', 'ยกเลิกแปลง', 5),
('caneGroups', 'กลุ่มตัดหินเหล็กไฟ', 1),
('caneGroups', 'กลุ่มตัดคูเมือง', 2),
('caneGroups', 'กลุ่มตัดตูมใหญ่', 3),
('caneGroups', 'กลุ่มบำรุงหินเหล็กไฟ', 4),
('caneGroups', 'กลุ่มบำรุงคูเมือง', 5),
('caneGroups', 'กลุ่มบำรุงตูมใหญ่', 6),
('canePlantModes', 'ไว้ตอ', 1),
('canePlantModes', 'ปลูกใหม่', 2),
('caneTypesByMode:ไว้ตอ', 'อ้อยตอ', 1),
('caneTypesByMode:ปลูกใหม่', 'อ้อยปลูกใหม่', 1),
('statusReasons:ไม่อนุมัติ', 'ข้อมูลแปลงไม่ถูกต้อง', 1),
('statusReasons:ไม่อนุมัติ', 'พิกัดไม่ตรงพื้นที่จริง', 2),
('statusReasons:ไม่อนุมัติ', 'เอกสารประกอบไม่ครบ', 3)
ON CONFLICT DO NOTHING;
