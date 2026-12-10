/**
 * ตรวจว่าชาวไร่แต่ละคนใน DB มีกี่แปลง — อิงตารางจริง
 *   Plot.farmerId  →  User.id
 *   User.keycloakId → Keycloak sub (ตอน login)
 *
 * ถ้า login แล้วไม่เห็นแปลง: ดูแถว username นั้นว่า plots = 0
 * หรือ keycloakId ว่าง/ไม่ตรงกับบัญชีที่ล็อกอิน
 *
 * รัน: npx tsx src/scripts/checkFarmerPlots.ts
 *   หรือ: npm run db:farmer-plots
 */
import "dotenv/config";
import { prisma } from "../prisma";

async function main() {
  const farmers = await prisma.user.findMany({
    where: { role: "FARMER" },
    select: {
      id: true,
      username: true,
      keycloakId: true,
      displayName: true,
      _count: { select: { plots: true } },
    },
    orderBy: { username: "asc" },
  });

  if (farmers.length === 0) {
    console.log("ไม่พบ User role=FARMER ใน DB");
    return;
  }

  console.log("username\tplots\tuser.id (Plot.farmerId)\tkeycloakId");
  console.log("-".repeat(100));
  let totalPlots = 0;
  for (const farmer of farmers) {
    const n = farmer._count.plots;
    totalPlots += n;
    console.log(
      `${farmer.username}\t${n}\t${farmer.id}\t${farmer.keycloakId}`,
    );
  }
  console.log("-".repeat(100));
  console.log(`ชาวไร่ ${farmers.length} คน / แปลงรวม ${totalPlots}`);
  console.log("");
  console.log("เทียบด้วย SQL:");
  console.log(`  SELECT u.username, u.id, u."keycloakId", COUNT(p.id) AS plots`);
  console.log(`  FROM "User" u`);
  console.log(`  LEFT JOIN "Plot" p ON p."farmerId" = u.id`);
  console.log(`  WHERE u.role = 'FARMER'`);
  console.log(`  GROUP BY u.id`);
  console.log(`  ORDER BY plots DESC;`);
}

main()
  .catch((err) => {
    console.error(err);
    process.exitCode = 1;
  })
  .finally(() => prisma.$disconnect());
