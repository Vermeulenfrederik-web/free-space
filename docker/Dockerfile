# Free Space als losse container (Synology, QNAP, Unraid, Linux, ...), zonder Home Assistant.
# Bouwen vanuit de hoofdmap van de repository:  docker build -f docker/Dockerfile -t free-space .
FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg && rm -rf /var/lib/apt/lists/*
COPY free_space/app /app
WORKDIR /app
ENV CATALOG_DB=/data/catalog.db \
    CATALOG_SHARE=/data/share \
    PORT=8099 \
    PYTHONUNBUFFERED=1
VOLUME /data
EXPOSE 8099
# Mappen die je onder /media koppelt, kan je vanuit de webpagina laten indexeren (op de server zelf, snel).
CMD ["python3", "-u", "/app/server.py", "--no-browser"]
