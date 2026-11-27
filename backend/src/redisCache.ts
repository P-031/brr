import Redis from "ioredis";

// lazyConnect — อย่าเปิด connection ตอน import; ถ้าไม่มี Redis
// (test/env ไม่มี) คำสั่งแรกค่อยลองต่อและล้มเร็วแทนค้าง retry
const redis = new Redis(process.env.REDIS_URL ?? "redis://127.0.0.1:6379", {
    lazyConnect: true,
    maxRetriesPerRequest: 1,
    retryStrategy: (times) => (times > 3 ? null : 200),
});

// กัน unhandled 'error' event กระแทก process ตอน Redis ล่ม
redis.on("error", () => {});

/**
 * Read-through cache — Redis ล่ม/ค่าเสีย → fallback load() ตรงเสมอ
 * ttlSec = วินาที (Redis EX) ไม่ใช่ ms
 */
export async function getOrSet<T>(key: string, load: () => Promise<T>, ttlSec = 60): Promise<T> {
    try {
        const hit = await redis.get(key);
        if (hit) return JSON.parse(hit) as T;
    } catch {
        // Redis ไม่ตอบ/ค่า parse ไม่ได้ — ตกไปโหลดสดข้างล่าง
    }
    const value = await load();
    try {
        await redis.set(key, JSON.stringify(value), "EX", ttlSec);
    } catch {
        // เขียน cache ไม่ได้ก็ไม่เป็นไร — ข้อมูลจริงถูกคืนอยู่แล้ว
    }
    return value;
}

export async function invalidate(key: string) {
    try {
        await redis.del(key);
    } catch {
        // Redis ล่ม — ไม่มีอะไรให้ล้าง
    }
}
