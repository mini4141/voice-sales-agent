# build context: repo root
FROM node:24-alpine AS widget
RUN npm install -g pnpm@12.3.4
WORKDIR /w
COPY web/widget/package.json web/widget/pnpm-lock.yaml web/widget/pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile
COPY web/widget/ ./
RUN pnpm build

FROM nginx:1.27-alpine
COPY mocks/demo-shop/nginx.conf /etc/nginx/conf.d/default.conf
COPY mocks/demo-shop/site/ /usr/share/nginx/html/
COPY --from=widget /w/dist/widget.js /usr/share/nginx/html/widget.js
COPY mocks/demo-shop/entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh
ENTRYPOINT ["/entrypoint.sh"]
