FROM python:3.12-slim AS base
RUN groupadd -r app && useradd -r -g app -d /app -s /sbin/nologin app
WORKDIR /app
ENV UV_CACHE_DIR=/tmp/uv-cache

COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

COPY shared/python /app/shared/python
COPY models /app/models
COPY services/anomaly-inference-api /app/services/anomaly-inference-api
WORKDIR /app/services/anomaly-inference-api

RUN uv sync --frozen --no-dev && chown -R app:app /tmp/uv-cache /app/services/anomaly-inference-api/.venv

EXPOSE 8000
USER app
ENTRYPOINT ["uv", "run", "uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
