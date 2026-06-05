<#
  deploy.ps1 — Deploy Loop ERP trên Windows Server (Docker + WSL2, Linux containers).
  Bản PowerShell thay cho deploy.sh (bash chỉ chạy trên Linux).

  Chạy TRÊN SERVER, trong thư mục repo đã clone:
      cd C:\loop
      .\deploy.ps1 -Domain loop.smartwork.com.vn

  Tham số:
    -Domain         Domain/IP public (mặc định: localhost). Dùng cho CORS + MinIO public URL.
    -Path           Thư mục repo (mặc định: thư mục hiện tại).
    -AdminPassword  Mật khẩu admin khởi tạo (mặc định: sinh ngẫu nhiên, in ra 1 lần).
#>
#Requires -Version 5.1
param(
  [string]$Domain = "localhost",
  [string]$Path = (Get-Location).Path,
  [string]$AdminPassword = ""
)
$ErrorActionPreference = "Stop"

function New-HexSecret([int]$bytes) {
  $b = New-Object byte[] $bytes
  ([System.Security.Cryptography.RandomNumberGenerator]::Create()).GetBytes($b)
  -join ($b | ForEach-Object { $_.ToString("x2") })
}

Write-Host "=== Loop Deploy (Windows) ===" -ForegroundColor Cyan
Write-Host "Domain: $Domain | Path: $Path"

# ── 1. Kiểm tra Docker đang chạy Linux containers ────────────────────────────
Write-Host "[1/5] Kiểm tra Docker..."
$serverOs = (docker version --format '{{.Server.Os}}' 2>$null)
if (-not $serverOs) { throw "Docker chưa chạy hoặc chưa cài. Mở Docker Desktop trước." }
if ($serverOs -ne 'linux') {
  throw "Docker đang ở chế độ '$serverOs' container — cần LINUX containers (WSL2). Đổi: Docker Desktop → Switch to Linux containers."
}
Write-Host "  Docker OK (Linux containers)" -ForegroundColor Green

# ── 2. Kiểm tra source code ──────────────────────────────────────────────────
Write-Host "[2/5] Kiểm tra source..."
if (-not (Test-Path (Join-Path $Path 'docker-compose.yml'))) {
  throw "Không thấy docker-compose.yml ở $Path. Hãy 'git clone' repo vào đây trước (hoặc dùng -Path)."
}
Set-Location $Path

# ── 3. Tạo .env (sinh secrets mạnh, KHÔNG ghi đè nếu đã có) ──────────────────
Write-Host "[3/5] Kiểm tra .env..."
$envFile = Join-Path $Path '.env'
if (-not (Test-Path $envFile)) {
  $jwt   = New-HexSecret 32
  $jwtR  = New-HexSecret 32
  $minio = New-HexSecret 24
  if (-not $AdminPassword) { $AdminPassword = (New-HexSecret 10) }  # 20 ký tự hex
  $stamp = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
  $content = @"
# === PRODUCTION ENV — Loop ERP (sinh tự động $stamp) ===
NODE_ENV=production
DEPLOYMENT_MODE=onprem
TENANT_ENFORCEMENT=false

# JWT (sinh ngẫu nhiên — KHÔNG chia sẻ)
JWT_SECRET=$jwt
JWT_REFRESH_SECRET=$jwtR

# CORS + public URL
CORS_ORIGIN=http://$Domain

# MinIO
MINIO_ACCESS_KEY=loop_minio_prod
MINIO_SECRET_KEY=$minio
MINIO_PUBLIC_URL=http://$Domain/storage

# Tài khoản admin khởi tạo (entrypoint seed lần đầu)
ADMIN_EMAIL=admin@loop.vn
ADMIN_PASSWORD=$AdminPassword

# SMTP (tuỳ chọn)
# SMTP_HOST=smtp.gmail.com
# SMTP_PORT=587
# SMTP_USER=your@email.com
# SMTP_PASS=your_app_password
# SMTP_FROM=noreply@$Domain
"@
  # Ghi UTF-8 KHÔNG BOM + LF (docker compose đọc .env chuẩn, tránh BOM làm hỏng dòng đầu)
  $content = $content -replace "`r`n", "`n"
  [System.IO.File]::WriteAllText($envFile, $content, (New-Object System.Text.UTF8Encoding($false)))
  Write-Host "  Đã tạo .env với secrets mạnh." -ForegroundColor Green
  Write-Host "  Admin đăng nhập: admin@loop.vn" -ForegroundColor Yellow
  Write-Host "  Mật khẩu admin:  $AdminPassword" -ForegroundColor Yellow
  Write-Host "  >>> LƯU LẠI mật khẩu này ngay (chỉ hiện 1 lần) <<<" -ForegroundColor Yellow
} else {
  Write-Host "  .env đã tồn tại — giữ nguyên (không ghi đè secrets)."
}

# ── 4. Build + khởi động ─────────────────────────────────────────────────────
Write-Host "[4/5] Build images + khởi động..."
# Native docker ghi tiến trình ra stderr — KHÔNG coi là lỗi PowerShell; kiểm $LASTEXITCODE thủ công.
$ErrorActionPreference = 'Continue'
docker compose build backend web
if ($LASTEXITCODE -ne 0) { throw "docker compose build thất bại (exit $LASTEXITCODE)" }
docker compose up -d
if ($LASTEXITCODE -ne 0) { throw "docker compose up thất bại (exit $LASTEXITCODE)" }

# ── 5. Healthcheck readiness (tối đa ~90s) ───────────────────────────────────
Write-Host "[5/5] Kiểm tra health..."
$ok = $false
for ($i = 0; $i -lt 45; $i++) {
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://localhost/health/readiness' -TimeoutSec 5
    if ($r.StatusCode -eq 200) { $ok = $true; break }
  } catch {}
  Start-Sleep -Seconds 2
}
Write-Host ""
if ($ok) {
  Write-Host "Deploy hoàn tất. Backend readiness OK." -ForegroundColor Green
  Write-Host "  Web: http://$Domain" -ForegroundColor Green
} else {
  Write-Host "Backend chưa sẵn sàng sau 90s. Xem log:" -ForegroundColor Red
  Write-Host "  docker compose logs --tail 80 backend"
}
Write-Host ""
Write-Host "Lệnh hữu ích:"
Write-Host "  docker compose ps"
Write-Host "  docker compose logs -f backend"
Write-Host "  docker compose restart backend"
Write-Host "  docker compose down"
