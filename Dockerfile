# Base stage for building dependencies and Next.js app
FROM node:24-bookworm-slim AS base

# Step 1: Install dependencies
FROM base AS deps
RUN apt-get update && apt-get install -y --no-install-recommends openssl && rm -rf /var/lib/apt/lists/*
WORKDIR /app

COPY package.json package-lock.json* ./
COPY prisma ./prisma/
COPY prisma.config.ts ./
COPY scripts ./scripts/

RUN npm ci

FROM deps AS migration
RUN chown -R node:node /app
USER node
CMD ["node", "scripts/migrate-safe.mjs"]

# Step 2: Build application
FROM base AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY . .

ENV NEXT_TELEMETRY_DISABLED=1

RUN npx prisma generate
RUN npm run build

# Step 3: Distroless Production Runner (Non-Root)
FROM gcr.io/distroless/nodejs24-debian12:nonroot AS runner
WORKDIR /app

ENV NODE_ENV=production
ENV NEXT_TELEMETRY_DISABLED=1
ENV PORT=3000
ENV HOSTNAME="0.0.0.0"

# Copy build artifacts
# The distroless runner uses uid 65532. The build context can contain
# restrictive (0700) upload-directory permissions from the installer,
# so this directory must belong to the non-root runtime user.
COPY --chown=65532:65532 --from=builder /app/public ./public
COPY --chown=65532:65532 --from=builder /app/public/uploads ./uploads
COPY --from=builder /app/.next/standalone ./
COPY --from=builder /app/.next/static ./.next/static
COPY --from=builder /app/prisma ./prisma

EXPOSE 3000

# Uploaded files live in a separately mounted, writable persistent volume.
ENV UPLOAD_DIR=/app/uploads

CMD ["server.js"]