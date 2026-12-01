ARG BUILD_FROM=ghcr.io/home-assistant/aarch64-base:latest
FROM $BUILD_FROM

RUN apk add --no-cache python3

COPY app /app
ENV CATALOG_DB=/data/catalog.db \
    CATALOG_SHARE=/share \
    PORT=8099 \
    PYTHONUNBUFFERED=1 \
    MALLOC_ARENA_MAX=2

CMD ["python3", "-u", "/app/server.py", "--no-browser", "--no-local-index"]
