FROM node:22-alpine AS base
RUN corepack enable && corepack prepare pnpm@11.3.0 --activate
WORKDIR /app

FROM base AS deps
COPY package.json pnpm-workspace.yaml pnpm-lock.yaml* ./
COPY apps/backend/package.json ./apps/backend/
COPY packages/shared/package.json ./packages/shared/
RUN pnpm install --frozen-lockfile --ignore-scripts

FROM base AS builder
# pnpm 11 chạy deps-status-check trước mỗi script → cần root manifest + tắt check
ENV npm_config_verify_deps_before_run=false
COPY --from=deps /app/node_modules ./node_modules
COPY --from=deps /app/apps/backend/node_modules ./apps/backend/node_modules
COPY --from=deps /app/packages/shared/node_modules ./packages/shared/node_modules
COPY package.json pnpm-workspace.yaml pnpm-lock.yaml* ./
COPY packages/shared ./packages/shared
COPY apps/backend ./apps/backend
COPY turbo.json tsconfig.base.json ./
RUN pnpm --filter @loop/shared build
RUN pnpm --filter backend build

FROM base AS runner
ENV NODE_ENV=production
ENV npm_config_verify_deps_before_run=false
# GIỮ NGUYÊN cấu trúc workspace: symlink pnpm trong apps/backend/node_modules trỏ
# ../../node_modules/.pnpm (store ở root). Flatten sẽ làm symlink overshoot → MODULE_NOT_FOUND.
COPY --from=builder /app/node_modules ./node_modules
COPY --from=builder /app/packages/shared ./packages/shared
COPY --from=builder /app/apps/backend/node_modules ./apps/backend/node_modules
COPY --from=builder /app/apps/backend/dist ./apps/backend/dist
COPY apps/backend/package.json ./apps/backend/package.json
COPY apps/backend/prisma ./apps/backend/prisma
COPY apps/backend/prisma.config.ts ./apps/backend/prisma.config.ts
COPY apps/backend/entrypoint.sh ./apps/backend/entrypoint.sh
WORKDIR /app/apps/backend
RUN chmod +x ./entrypoint.sh
EXPOSE 3000
ENTRYPOINT ["./entrypoint.sh"]
