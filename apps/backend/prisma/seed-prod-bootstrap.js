'use strict';
/**
 * seed-prod-bootstrap.js — Khởi tạo TỐI THIỂU cho production (idempotent).
 * Chạy sau `prisma db push` trong entrypoint. KHÔNG tạo dữ liệu demo.
 *
 * Tạo:
 *   1. Default tenant (loop-default-tenant-001) — bắt buộc cho FK tenant_id.
 *   2. Toàn bộ permission codes + role-permission mapping (qua seed-permissions.js).
 *   3. 1 user ADMIN (email/password lấy từ env) — bỏ qua nếu đã tồn tại.
 *
 * Env dùng:
 *   DATABASE_URL   — bắt buộc
 *   ADMIN_EMAIL    — mặc định admin@loop.vn
 *   ADMIN_PASSWORD — bắt buộc (nếu thiếu → bỏ qua tạo admin, log cảnh báo)
 *
 * Dùng pg trực tiếp (Prisma v7 cần adapter riêng cho script độc lập).
 */

try { require('dotenv').config(); } catch (e) {}

const { Client } = require('pg');
const bcrypt = require('bcrypt');
const { seedPermissions } = require('./seed-permissions');

const DEFAULT_TENANT_ID = 'loop-default-tenant-001';
const DATABASE_URL = process.env.DATABASE_URL;
const ADMIN_EMAIL = (process.env.ADMIN_EMAIL || 'admin@loop.vn').trim();
const ADMIN_PASSWORD = process.env.ADMIN_PASSWORD;

async function main() {
  if (!DATABASE_URL) {
    console.error('[bootstrap] DATABASE_URL chưa được đặt — DỪNG.');
    process.exit(1);
  }

  const client = new Client({ connectionString: DATABASE_URL });
  await client.connect();

  try {
    // 1. Default tenant ──────────────────────────────────────────────────────
    const t = await client.query(`SELECT id FROM tenants WHERE slug = 'default' LIMIT 1`);
    if (t.rows.length === 0) {
      await client.query(
        `INSERT INTO tenants (id, name, slug, is_default, timezone, is_active, created_at, updated_at)
         VALUES ($1, 'Loop', 'default', true, 'Asia/Ho_Chi_Minh', true, NOW(), NOW())
         ON CONFLICT (id) DO NOTHING`,
        [DEFAULT_TENANT_ID],
      );
      console.log('[bootstrap] ✓ Default tenant tạo mới:', DEFAULT_TENANT_ID);
    } else {
      console.log('[bootstrap] ✓ Default tenant đã tồn tại:', t.rows[0].id);
    }

    // 2. Permissions + role mapping (idempotent ON CONFLICT) ──────────────────
    await seedPermissions(client);
    console.log('[bootstrap] ✓ Permissions seeded');

    // 3. Admin user ───────────────────────────────────────────────────────────
    const existing = await client.query(`SELECT id FROM users WHERE email = $1 LIMIT 1`, [ADMIN_EMAIL]);
    if (existing.rows.length > 0) {
      console.log('[bootstrap] ✓ Admin đã tồn tại, giữ nguyên:', ADMIN_EMAIL);
    } else if (!ADMIN_PASSWORD || ADMIN_PASSWORD.trim() === '') {
      console.warn('[bootstrap] ⚠ ADMIN_PASSWORD chưa đặt — BỎ QUA tạo admin. Đặt ADMIN_PASSWORD rồi deploy lại.');
    } else {
      const hash = await bcrypt.hash(ADMIN_PASSWORD, 12);
      await client.query(
        `INSERT INTO users (id, email, password_hash, name, role, is_active, is_platform_admin, token_version, created_at, updated_at)
         VALUES (gen_random_uuid(), $1, $2, 'Administrator', 'ADMIN'::"Role", true, true, 0, NOW(), NOW())
         ON CONFLICT (email) DO NOTHING`,
        [ADMIN_EMAIL, hash],
      );
      console.log('[bootstrap] ✓ Admin tạo mới:', ADMIN_EMAIL);
    }

    console.log('[bootstrap] Hoàn thành.');
  } finally {
    await client.end();
  }
}

main().catch((e) => {
  console.error('[bootstrap] Lỗi:', e.message);
  process.exit(1);
});
