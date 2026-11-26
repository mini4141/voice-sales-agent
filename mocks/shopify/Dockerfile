# build context: repo root
FROM golang:1.26-alpine AS build
WORKDIR /src
COPY mocks/shopify/ ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/app .

FROM alpine:3.21
RUN adduser -D -u 10001 app
COPY --from=build /out/app /app
COPY mocks/data/products.json /data/products.json
USER app
ENTRYPOINT ["/app"]
