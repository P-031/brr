import type { NextFunction, Request, Response } from "express";
import { createRemoteJWKSet, jwtVerify, type JWTPayload } from "jose";
import { roleFromRealmRoles } from "./access";
import { env } from "./env";
import { HttpError } from "./http";
import { prisma } from "./prisma";
import type { AuthUser } from "./types";

const jwks = createRemoteJWKSet(
  new URL(`/realms/${env.keycloakRealm}/protocol/openid-connect/certs`, `${env.keycloakBaseUrl}/`),
);

function textClaim(payload: JWTPayload, key: string): string | undefined {
  const value = payload[key];
  if (typeof value !== "string") return undefined;
  const trimmed = value.trim();
  return trimmed === "" ? undefined : trimmed;
}

function realmRoles(payload: JWTPayload): string[] {
  const access = payload.realm_access;
  if (!access || typeof access !== "object" || !("roles" in access) || !Array.isArray(access.roles)) {
    return [];
  }
  return access.roles.filter((role): role is string => typeof role === "string");
}

export function currentUser(req: Request): AuthUser {
  if (!req.user) throw new HttpError(401, "ต้องเข้าสู่ระบบ");
  return req.user;
}

export function requireAuth(req: Request, _res: Response, next: NextFunction) {
  authenticate(req).then(() => next(), next);
}

/**
 * หาแถว User ใน DB ที่ต้องใช้ตอน login — อิงตารางจริง:
 *   Plot.farmerId = User.id
 *   User.keycloakId = Keycloak sub
 *
 * ลำดับ: keycloakId ตรง → ใช้แถวนั้น; ไม่เจอ → หา username เดิมแล้ว
 * ผูก keycloakId ใหม่เข้าแถวนั้น (กันสร้าง User ใหม่แล้วแปลงหลุดเพราะ
 * farmerId ชี้แถวเก่า); ไม่มีทั้งคู่ → สร้างแถวใหม่
 */
export async function resolveDbUser(input: {
  keycloakId: string;
  username: string;
  role: AuthUser["role"];
  displayName: string;
}) {
  const existingByKeycloak = await prisma.user.findUnique({
    where: { keycloakId: input.keycloakId },
  });
  if (existingByKeycloak) {
    return prisma.user.update({
      where: { id: existingByKeycloak.id },
      data: {
        username: input.username,
        role: input.role,
        displayName: input.displayName,
      },
    });
  }

  // ไม่เจอ keycloakId — ผูกเข้า User.username เดิมเพื่อคง Plot.farmerId
  const existingByUsername = await prisma.user.findUnique({
    where: { username: input.username },
  });
  if (existingByUsername) {
    return prisma.user.update({
      where: { id: existingByUsername.id },
      data: {
        keycloakId: input.keycloakId,
        role: input.role,
        displayName: input.displayName,
      },
    });
  }

  return prisma.user.create({
    data: {
      keycloakId: input.keycloakId,
      username: input.username,
      role: input.role,
      displayName: input.displayName,
    },
  });
}

export async function authenticate(req: Request): Promise<void> {
  const header = req.header("authorization");
  if (!header?.startsWith("Bearer ")) throw new HttpError(401, "ต้องเข้าสู่ระบบ");
  const token = header.slice("Bearer ".length).trim();
  if (!token) throw new HttpError(401, "ต้องเข้าสู่ระบบ");

  let payload: JWTPayload;
  try {
    const verified = await jwtVerify(token, jwks, { issuer: env.keycloakIssuers });
    payload = verified.payload;
  } catch {
    throw new HttpError(401, "โทเคนไม่ถูกต้องหรือหมดอายุ");
  }

  if (payload.azp !== env.keycloakClientId) throw new HttpError(401, "โทเคนไม่ใช่ของแอปนี้");
  if (typeof payload.sub !== "string" || payload.sub === "") throw new HttpError(401, "โทเคนไม่มีผู้ใช้");

  const role = roleFromRealmRoles(realmRoles(payload));
  const username = textClaim(payload, "preferred_username") ?? payload.sub;
  const displayName = textClaim(payload, "name") ?? username;

  const user = await resolveDbUser({
    keycloakId: payload.sub,
    username,
    role,
    displayName,
  });

  // req.user.id = User.id ใน DB (= ค่าที่ Plot.farmerId อ้าง) ไม่ใช่ Keycloak sub
  req.user = {
    id: user.id,
    keycloakId: user.keycloakId,
    username: user.username,
    role: user.role,
    displayName: user.displayName,
    phone: user.phone,
    email: user.email,
    photoUrl: user.photoUrl,
  };
}
