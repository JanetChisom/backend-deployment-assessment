FROM golang:1.25-alpine AS builder
WORKDIR /app

COPY Server/MuchToDo/go.mod Server/MuchToDo/go.sum ./
RUN go mod download

COPY Server/MuchToDo/ .
RUN CGO_ENABLED=0 GOOS=linux go build -o muchtodo-api ./cmd/api

FROM alpine:3.22
WORKDIR /app

RUN apk add --no-cache ca-certificates wget
RUN addgroup -S app && adduser -S appuser -G app

COPY --from=builder --chown=appuser:app /app/muchtodo-api ./muchtodo-api

USER appuser
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -q --spider http://127.0.0 || exit 1

CMD ["./muchtodo-api"]
