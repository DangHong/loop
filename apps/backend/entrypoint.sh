#!/bin/sh
set -e

# Đồng bộ schema bằng `db push` (KHÔNG --accept-data-loss) thay cho `migrate deploy`
# (history migration bị drift → migrate deploy hỏng trên DB mới). db push:
#  - thay đổi ADDITIVE (thêm bảng/cột/index) → áp tự động;
#  - thay đổi PHÁ HỦY (drop) → LỖI an toàn (container thoát) thay vì âm thầm mất dữ liệu
#    → người vận hành xem lại (xem DEPLOYMENT.md). Index go-live đã nằm trong schema → tự tạo.
echo "Syncing database schema (prisma db push)..."
# Gọi shim trực tiếp (KHÔNG qua `node` — pnpm shim là shell script, node parse sẽ lỗi)
node_modules/.bin/prisma db push

# Khởi tạo tối thiểu (idempotent): default tenant + permissions + admin.
# Non-fatal: lỗi seed KHÔNG chặn app boot (tránh crash-loop). Xem log nếu admin thiếu.
echo "Bootstrapping initial data (tenant + permissions + admin)..."
node prisma/seed-prod-bootstrap.js || echo "⚠ Bootstrap gặp lỗi — app vẫn khởi động, kiểm tra log phía trên."

echo "Starting application..."
exec node dist/src/main
