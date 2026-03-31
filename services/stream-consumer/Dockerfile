FROM python:3.12-slim AS base
RUN groupadd -r app && useradd -r -g app -d /app -s /sbin/nologin app
WORKDIR /app
ENV UV_CACHE_DIR=/tmp/uv-cache

COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

COPY shared/python /app/shared/python
COPY services/stream-consumer /app/services/stream-consumer
WORKDIR /app/services/stream-consumer

RUN uv sync --frozen --no-dev && chown -R app:app /tmp/uv-cache /app/services/stream-consumer/.venv

EXPOSE 8080
USER app
ENTRYPOINT ["uv", "run", "python", "main.py"]
