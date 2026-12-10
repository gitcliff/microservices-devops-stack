# =========================================================
# Production Layer (Hardened)
# =========================================================
# order-service is plain JavaScript — no TypeScript build stage needed.
# Pin base image to a specific digest for reproducible builds.
# To update: run `docker pull node:22-alpine` and replace the digest below.
ARG NODE_IMAGE=node:22-alpine@sha256:1314fb30ec37592d5845e5a160d522c0e680972aa534549940b8d73bde88481a
FROM ${NODE_IMAGE}

WORKDIR /app

# 1. Upgrade OS packages, set up non-root user
RUN apk upgrade --no-cache \
 && addgroup -g 1001 -S nodejs \
 && adduser -S nodejs -u 1001 -G nodejs

# 2. Install production dependencies cleanly using npm ci
COPY services/order-service/package*.json ./
RUN npm ci --omit=dev --ignore-scripts && npm cache clean --force

# 3. Patch npm-bundled packages with CVE fixes (after npm ci, so install isn't affected)
RUN cd /tmp && npm init -y 2>/dev/null \
 && npm install tar@8.0.2 cross-spawn@7.1.1 2>/dev/null \
 && rm -rf /usr/local/lib/node_modules/npm/node_modules/tar \
 && cp -r /tmp/node_modules/tar /usr/local/lib/node_modules/npm/node_modules/tar \
 && rm -rf /usr/local/lib/node_modules/npm/node_modules/cross-spawn \
 && cp -r /tmp/node_modules/cross-spawn /usr/local/lib/node_modules/npm/node_modules/cross-spawn \
 && rm -rf /tmp/* /root/.npm

# 4. Copy application source and shared modules
COPY services/order-service/src ./src
COPY shared ./shared

# 5. Correct ownership of app files to non-root user
RUN chown -R nodejs:nodejs /app

USER nodejs

EXPOSE 3004

CMD ["node", "--require", "./shared/tracing.js", "src/server.js"]
