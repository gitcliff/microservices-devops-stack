# Frontend Dockerfile — multi-stage build
# Pin base image to a specific digest for reproducible builds.
# To update: run `docker pull node:22-alpine` and replace the digest below.
ARG NODE_IMAGE=node:22-alpine@sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400

# =========================================================
# Stage 1: Build
# =========================================================
FROM ${NODE_IMAGE} AS builder

WORKDIR /app

# Copy package files and install dependencies (including devDependencies for the build)
COPY package*.json ./
RUN npm install --production=false

# Copy source code and build static assets
COPY . .
RUN npm run build

# =========================================================
# Stage 2: Production (only static files + serve)
# =========================================================
FROM ${NODE_IMAGE}

# Upgrade OS packages
RUN apk upgrade --no-cache

# Install serve globally
RUN npm install -g serve

# Patch npm-bundled packages with CVE fixes (tar, cross-spawn)
RUN cd /tmp && npm init -y 2>/dev/null \
 && npm install tar@8.0.2 cross-spawn@7.1.1 2>/dev/null \
 && rm -rf /usr/local/lib/node_modules/npm/node_modules/tar \
 && cp -r /tmp/node_modules/tar /usr/local/lib/node_modules/npm/node_modules/tar \
 && rm -rf /usr/local/lib/node_modules/npm/node_modules/cross-spawn \
 && cp -r /tmp/node_modules/cross-spawn /usr/local/lib/node_modules/npm/node_modules/cross-spawn \
 && rm -rf /tmp/* /root/.npm

# Drop to non-root user for runtime (node user ships with node:alpine, uid 1000)
RUN mkdir -p /app && chown node:node /app
USER node

WORKDIR /app

# Copy only the built static files from the builder stage
COPY --from=builder --chown=node:node /app/build ./build

EXPOSE 3000

CMD ["serve", "-s", "build", "-l", "3000", "--single"]
