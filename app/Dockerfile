FROM node:24-alpine

# Security fixes released since the base image was made.
RUN apk upgrade --no-cache

WORKDIR /app
COPY package.json package-lock.json ./

# npm is only needed to install the packages, so it is removed afterwards.
RUN npm ci --omit=dev --ignore-scripts \
    && npm cache clean --force \
    && rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx

COPY server.js ./

USER node
HEALTHCHECK --interval=5s --timeout=4s --start-period=10s --retries=3 \
    CMD wget -q -O /dev/null http://127.0.0.1:3000/health
CMD ["node", "server.js"]
