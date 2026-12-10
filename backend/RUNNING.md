# วิธีรัน BRR backend

## รันด้วย Docker (แนะนำ)
1. คัดลอก `.env.example` เป็น `.env` แล้วใส่ค่าให้ครบ (ต้องมี `CORS_ORIGINS`)
2. เปิด Keycloak ที่พอร์ต 8080
3. รันคำสั่งในโฟลเดอร์ `backend`
   ```powershell
   docker compose -f compose.yaml up -d --build
   docker compose -f compose.yaml exec api npx prisma migrate deploy
   ```
4. เช็กว่าพร้อมใช้งาน: `curl.exe http://127.0.0.1:3000/ready` ต้องได้ `{"ok":true}`

## รันแบบพัฒนา (ดีบักได้)
1. ปิด api ใน Docker: `docker compose -f compose.yaml stop api`
2. เปิด JavaScript Debug Terminal ใน VS Code แล้วรัน `npm run dev`

## คำสั่งที่ใช้บ่อย
- ดู log: `docker compose -f compose.yaml logs -f api`
- ปิดทุกอย่าง: `docker compose -f compose.yaml down`
- ดู cache: `docker compose -f compose.yaml exec redis redis-cli KEYS "*"`
- รันเทส: `npm test`

## ก่อนขึ้นเซิร์ฟเวอร์จริง
- เอา `ALLOW_ISSUER_ALIASES` และ `LOG_REQUESTS` ออกจาก `compose.yaml`
- ตั้ง `CORS_ORIGINS` เป็นโดเมนจริง และให้ Keycloak ใช้ HTTPS

## ชาวไร่ไม่เห็นแปลง (อิง DB)
- แปลงผูกที่ `Plot.farmerId = User.id` — login ผูก Keycloak sub เข้า `User.keycloakId`
- ถ้า Keycloak ถูกล้าง sub ใหม่ ระบบหา `User.username` เดิมแล้วอัปเดต `keycloakId` ให้ (ไม่สร้างแถวใหม่จนแปลงหลุด)
- เช็กจำนวนแปลงต่อชาวไร่: `npm run db:farmer-plots`

## กฎ
- migration ที่รันไปแล้ว ห้ามแก้ ให้เขียน migration ใหม่แทน