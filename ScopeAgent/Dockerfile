# syntax=docker/dockerfile:1.7
# HoldMyScope AI Service - production image.
#   docker build -t holdmyscope-ai .
#   docker build --build-arg EXTRAS="ocr audio embeddings" -t holdmyscope-ai:full .
# Secrets are never baked in: pass them at runtime (env / secret store).

ARG PYTHON_VERSION=3.12

FROM python:${PYTHON_VERSION}-slim AS builder
COPY --from=ghcr.io/astral-sh/uv:0.11 /uv /usr/local/bin/uv
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=never
ARG EXTRAS="ocr"
WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --no-dev $(for e in ${EXTRAS}; do printf -- "--extra %s " "$e"; done)

FROM python:${PYTHON_VERSION}-slim AS runtime
# tesseract: OCR fallback; libgl1/libglib2.0-0: required by rapidocr's OpenCV wheels.
RUN apt-get update \
 && apt-get install -y --no-install-recommends tesseract-ocr libgl1 libglib2.0-0 \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --create-home --uid 10001 app
WORKDIR /app
COPY --from=builder /app/.venv /app/.venv
COPY app ./app
COPY migrations ./migrations
COPY alembic.ini ./
ENV PATH="/app/.venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 \
    APP_ENV=production LOG_FORMAT=json DEBUG=false \
    STORAGE_LOCAL_ROOT=/data/object-store
RUN mkdir -p /data/object-store && chown -R app /data
USER app
EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=4).status == 200 else 1)"
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--proxy-headers", "--forwarded-allow-ips", "*"]
