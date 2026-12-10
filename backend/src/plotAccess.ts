import type { Prisma } from "@prisma/client";
import { readBoundary } from "./boundary";
import { HttpError } from "./http";
import { prisma } from "./prisma";
import { plotDetail } from "./serialize";
import type { AuthUser } from "./types";

export const summarySelect = {
  id: true,
  name: true,
  variety: true,
  areaSqm: true,
  centerLat: true,
  centerLng: true,
  version: true,
  surveyedAt: true,
  createdAt: true,
  updatedAt: true,
  farmerId: true,
  season: true,
  officerName: true,
  project: true,
  caneGroup: true,
  zone: true,
  province: true,
  district: true,
  subdistrict: true,
  village: true,
  rootNo: true,
  sequenceNo: true,
  prevPlotNo: true,
  caneType: true,
  caneVariety: true,
  photoUrl: true,
  ownership: true,
  terrain: true,
  hasLoss: true,
  lossRai: true,
  targetYield: true,
  note: true,
  groupKind: true,
  status: true,
  cutStatus: true,
  plantedAt: true,
  maintainGroup: true,
  harvestGroup: true,
  farmer: { select: { id: true, username: true, displayName: true, phone: true, email: true } },
} satisfies Prisma.PlotSelect;

export type PlotSummaryRow = Prisma.PlotGetPayload<{ select: typeof summarySelect }>;

/**
 * รายการ farmerId ที่ใช้กรอง Plot ใน DB
 * - mine=true → เฉพาะแปลงของ User นี้เอง (`Plot.farmerId = user.id`)
 *   ใช้แท็บ "แปลงของฉัน" ทั้งชาวไร่และเจ้าหน้าที่ (เช่น tsf01 มี ≤10 แปลง)
 * - ชาวไร่ (ไม่ mine) → เหมือน mine อยู่แล้ว
 * - เจ้าหน้าที่ → ชาวไร่ใน FarmerCare หรือคนที่ขอมาถ้าอยู่ในความดูแล
 */
export async function farmerIdsForList(
  user: AuthUser,
  requestedFarmerId: string | undefined,
  opts?: { mine?: boolean },
): Promise<string[]> {
  // อิงตาราง: Plot.farmerId = User.id ของคนที่ล็อกอิน
  if (opts?.mine || user.role === "FARMER") return [user.id];

  const links = await prisma.farmerCare.findMany({
    where: { officerId: user.id },
    select: { farmerId: true },
  });
  const assigned = new Set(links.map((link) => link.farmerId));
  if (!requestedFarmerId) return [...assigned];
  if (!assigned.has(requestedFarmerId)) throw new HttpError(404, "ไม่พบชาวไร่");
  return [requestedFarmerId];
}

export async function visiblePlot(user: AuthUser, plotId: string): Promise<PlotSummaryRow> {
  const plot = await prisma.plot.findUnique({
    where: { id: plotId },
    select: summarySelect,
  });
  if (!plot) throw new HttpError(404, "ไม่พบแปลง");

  if (user.role === "FARMER") {
    if (plot.farmerId !== user.id) throw new HttpError(404, "ไม่พบแปลง");
    return plot;
  }

  const link = await prisma.farmerCare.findUnique({
    where: { officerId_farmerId: { officerId: user.id, farmerId: plot.farmerId } },
  });
  if (!link) throw new HttpError(404, "ไม่พบแปลง");
  return plot;
}

export function requireFarmer(user: AuthUser): void {
  if (user.role !== "FARMER") throw new HttpError(403, "เฉพาะชาวไร่ที่แก้ข้อมูลได้");
}

export async function ownedPlot(user: AuthUser, plotId: string) {
  requireFarmer(user);
  const plot = await prisma.plot.findUnique({ where: { id: plotId } });
  if (!plot || plot.farmerId !== user.id) throw new HttpError(404, "ไม่พบแปลง");
  return plot;
}

export async function toDetail(plot: PlotSummaryRow) {
  return plotDetail({ ...plot, points: await readBoundary(plot.id) });
}
