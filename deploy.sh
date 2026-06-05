#!/bin/bash
# deploy.sh — Script deploy Loop lên server production
# Chạy lệnh này trên SERVER (không phải máy local)
set -e

echo "=== Loop Deploy Script ==="
echo "Target: http://loop.smartwork.com.vn"
echo ""

# ─── 1. Cài Docker ────────────────────────────────────────────────────────────
install_docker() {
  echo "[1/5] Cài Docker..."
  curl -fsSL https://get.docker.com | sh
  systemctl enable docker
  systemctl start docker
  # Cài Docker Compose plugin
  apt-get install -y docker-compose-plugin 2>/dev/null || \
    yum install -y docker-compose-plugin 2>/dev/null || true
  echo "Docker version: $(docker --version)"
  echo "Compose version: $(docker compose version)"
}

# ─── 2. Clone hoặc pull code ──────────────────────────────────────────────────
setup_code() {
  echo "[2/5] Lấy source code..."
  if [ -d "/opt/loop/.git" ]; then
    cd /opt/loop
    git pull origin main
  else
    mkdir -p /opt/loop
    git clone "${LOOP_REPO_URL:-https://github.com/bvn2ky7tk2-hash/loop.git}" /opt/loop
    cd /opt/loop
  fi
}

# ─── 3. Tạo file .env ────────────────────────────────────────────────────────
setup_env() {
  echo "[3/5] Kiểm tra .env..."
  if [ ! -f "/opt/loop/.env" ]; then
    echo "Chưa có .env — sinh secrets MẠNH tự động (openssl rand)"

    # Domain: lấy từ biến môi trường LOOP_DOMAIN, mặc định loop.smartwork.com.vn
    DOMAIN="${LOOP_DOMAIN:-loop.smartwork.com.vn}"
    JWT_SECRET="$(openssl rand -hex 32)"
    JWT_REFRESH_SECRET="$(openssl rand -hex 32)"
    MINIO_SECRET_KEY="$(openssl rand -hex 24)"
    # Mật khẩu admin: từ ADMIN_PASSWORD nếu có, ngược lại sinh ngẫu nhiên
    ADMIN_PASSWORD="${ADMIN_PASSWORD:-$(openssl rand -base64 18 | tr -d '/+=' | head -c 20)}"

    cat > /opt/loop/.env << ENVEOF
# === PRODUCTION ENV — Loop ERP (sinh tự động $(date -u +%Y-%m-%dT%H:%M:%SZ)) ===
NODE_ENV=production
DEPLOYMENT_MODE=onprem
TENANT_ENFORCEMENT=false

# JWT (sinh ngẫu nhiên — KHÔNG chia sẻ)
JWT_SECRET=${JWT_SECRET}
JWT_REFRESH_SECRET=${JWT_REFRESH_SECRET}

# CORS + public URL
CORS_ORIGIN=http://${DOMAIN}

# MinIO
MINIO_ACCESS_KEY=loop_minio_prod
MINIO_SECRET_KEY=${MINIO_SECRET_KEY}
MINIO_PUBLIC_URL=http://${DOMAIN}/storage

# Tài khoản admin khởi tạo (entrypoint seed lần đầu)
ADMIN_EMAIL=admin@loop.vn
ADMIN_PASSWORD=${ADMIN_PASSWORD}

# SMTP (tuỳ chọn)
# SMTP_HOST=smtp.gmail.com
# SMTP_PORT=587
# SMTP_USER=your@email.com
# SMTP_PASS=your_app_password
# SMTP_FROM=noreply@${DOMAIN}
ENVEOF

    chmod 600 /opt/loop/.env
    echo ""
    echo "✅ Đã tạo /opt/loop/.env với secrets mạnh."
    echo "   👤 Admin đăng nhập: admin@loop.vn"
    echo "   🔑 Mật khẩu admin:  ${ADMIN_PASSWORD}"
    echo "   ⚠️  LƯU LẠI mật khẩu này ngay (chỉ hiển thị 1 lần)."
    echo ""
  else
    echo ".env đã tồn tại — giữ nguyên (không ghi đè secrets)"
  fi
}

# ─── 4. Build và chạy Docker Compose ─────────────────────────────────────────
start_services() {
  echo "[4/5] Build và khởi động services..."
  cd /opt/loop
  docker compose pull postgres redis minio 2>/dev/null || true
  docker compose build --no-cache backend web
  docker compose up -d
  echo "Chờ services khởi động..."
  sleep 10
  docker compose ps
}

# ─── 5. Kiểm tra health ───────────────────────────────────────────────────────
health_check() {
  echo "[5/5] Kiểm tra health..."
  sleep 5
  # Readiness (public, qua nginx → backend:3000). Thử tối đa ~60s.
  ok=0
  for i in $(seq 1 30); do
    if curl -sf http://localhost/health/readiness > /dev/null 2>&1; then ok=1; break; fi
    sleep 2
  done
  if [ "$ok" = "1" ]; then
    echo "✅ Backend API: OK (readiness)"
  else
    echo "⚠️  Backend chưa sẵn sàng — xem log: docker compose logs backend"
  fi

  if curl -sf http://localhost/ > /dev/null 2>&1; then
    echo "✅ Web App: OK"
  else
    echo "⚠️  Web App chưa sẵn sàng — xem log: docker compose logs web"
  fi

  echo ""
  echo "=== Deploy hoàn tất ==="
  echo "Web: http://loop.smartwork.com.vn"
  echo "API: http://loop-api.smartwork.com.vn"
  echo ""
  echo "Lệnh hữu ích:"
  echo "  docker compose logs -f          # xem log realtime"
  echo "  docker compose logs backend     # log backend"
  echo "  docker compose restart backend  # restart backend"
  echo "  docker compose down             # tắt tất cả"
}

# ─── Main ─────────────────────────────────────────────────────────────────────
install_docker
setup_code
setup_env
start_services
health_check
