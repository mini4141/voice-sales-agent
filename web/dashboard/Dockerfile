# build context: web/dashboard/
FROM node:24-alpine AS build
ARG BASE_PATH=""
ARG BFF_URL="http://bff:3000"
ENV BASE_PATH=$BASE_PATH BFF_URL=$BFF_URL NEXT_TELEMETRY_DISABLED=1
RUN npm install -g pnpm@12.3.4
WORKDIR /app
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile
COPY . .
RUN mkdir -p public && pnpm build

FROM node:24-alpine
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 HOSTNAME=0.0.0.0 PORT=3000
WORKDIR /app
COPY --from=build /app/.next/standalone ./
COPY --from=build /app/.next/static ./.next/static
COPY --from=build /app/public ./public
USER node
EXPOSE 3000
CMD ["node", "server.js"]
