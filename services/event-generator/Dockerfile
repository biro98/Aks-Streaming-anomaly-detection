FROM python:3.12-slim AS base
RUN groupadd -r app && useradd -r -g app -d /app -s /sbin/nologin app
WORKDIR /app
ENV UV_CACHE_DIR=/tmp/uv-cache

COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

# shared lib
COPY shared/python /app/shared/python

# service
COPY services/event-generator /app/services/event-generator
WORKDIR /app/services/event-generator

RUN uv sync --frozen --no-dev && chown -R app:app /tmp/uv-cache /app/services/event-generator/.venv

USER app
ENTRYPOINT ["uv", "run", "python", "main.py"]
