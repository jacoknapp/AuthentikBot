ARG GO_IMAGE=golang:alpine
ARG ALPINE_IMAGE=alpine:latest
FROM --platform=$BUILDPLATFORM ${GO_IMAGE} AS builder
ENV GOTOOLCHAIN=local
WORKDIR /app

# Install build dependencies
RUN apk add --no-cache git || apk add --no-cache git

# Copy go mod files
COPY go.mod go.sum ./

# Download dependencies
RUN go mod download && go mod verify

# Copy source code
COPY . .

# Build the application
ARG TARGETOS
ARG TARGETARCH
ARG TARGETVARIANT
RUN set -eu; \
    if [ "$TARGETARCH" = arm ]; then export GOARM="${TARGETVARIANT#v}"; fi; \
    CGO_ENABLED=0 GOOS="$TARGETOS" GOARCH="$TARGETARCH" go build -trimpath -mod=readonly -o authentik-bot .

# Runtime stage
FROM ${ALPINE_IMAGE}

# Retry with Alpine's other CDN endpoint. Never proceed with stale indexes.
RUN set -eu; \
    if ! apk upgrade --no-cache; then \
        sed -i 's|https://cdn.alpinelinux.org/|https://dl-cdn.alpinelinux.org/alpine/|g' /etc/apk/repositories; \
        apk upgrade --no-cache; \
    fi; \
    adduser -D -g "" appuser

WORKDIR /home/appuser

# Copy binary from builder
COPY --from=builder /app/authentik-bot .

USER appuser
# Exercise the target binary without connecting to any external service.
RUN ./authentik-bot 2>&1 | grep -F "Missing required environment variable: DISCORD_TOKEN"

# Health check
# NOTE: this image's `pgrep` is busybox (/usr/bin/pgrep -> /bin/busybox) and does
# not reliably match the process name, which reports false "unhealthy" and lets an
# autoheal watcher restart-loop the container. Use the proven ps-based check.
HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
    CMD ps aux | grep '[a]uthentik-bot' || exit 1

CMD ["./authentik-bot"]
