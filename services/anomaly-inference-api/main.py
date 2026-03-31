"""Anomaly Inference API — FastAPI service for real-time scoring."""

from __future__ import annotations

import threading
import time
from collections import deque
from contextlib import asynccontextmanager
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from fastapi import FastAPI, HTTPException
from prometheus_client import make_asgi_app
from pydantic import BaseModel, Field

from common.config import get_settings
from common.logging import get_logger, setup_logging
from common.model_interfaces import AnomalyModel, load_model
from common.telemetry import anomalies_detected_total, events_scored_total

logger = get_logger(__name__)
settings = get_settings()

_models: dict[str, AnomalyModel] = {}

# ─── In-memory metrics ring buffer (last 10 min, 1-second resolution) ─────
_WINDOW = 600  # 10 minutes
_lock = threading.Lock()
_score_events: deque[dict] = deque(maxlen=10_000)
_recent_alerts: deque[dict] = deque(maxlen=50)


@asynccontextmanager
async def lifespan(app: FastAPI):
    setup_logging(settings.log_level, settings.log_format)
    logger.info("loading_models")
    for domain in ("manufacturing", "finance"):
        model_dir = Path("models") / domain
        _models[domain] = load_model(domain, model_dir if model_dir.exists() else None)
        logger.info("model_loaded", domain=domain, version=_models[domain].version())
    yield
    _models.clear()


app = FastAPI(
    title="Anomaly Inference API",
    version="0.1.0",
    lifespan=lifespan,
)

# Mount Prometheus metrics
metrics_app = make_asgi_app()
app.mount("/metrics", metrics_app)


class ScoreRequest(BaseModel):
    features: dict[str, float]
    raw_event: dict[str, Any] = Field(default_factory=dict)
    domain: str = "manufacturing"


class ScoreResponse(BaseModel):
    anomaly_score: float
    anomaly_label: str
    reason_codes: list[str]
    contributing_factors: dict[str, float]
    model_version: str
    scored_at: str


@app.get("/health")
async def health():
    return {"status": "ok"}


@app.get("/ready")
async def readiness():
    if not _models:
        raise HTTPException(status_code=503, detail="Models not loaded")
    return {"status": "ready", "models": list(_models.keys())}


@app.post("/score", response_model=ScoreResponse)
async def score(req: ScoreRequest):
    model = _models.get(req.domain)
    if model is None:
        raise HTTPException(status_code=400, detail=f"Unknown domain: {req.domain}")

    anomaly_score, anomaly_label, reason_codes = model.score(req.features)

    events_scored_total.labels(domain_mode=req.domain, anomaly_label=anomaly_label).inc()
    if anomaly_label != "normal":
        severity = "high" if anomaly_score > 0.7 else "medium"
        anomalies_detected_total.labels(domain_mode=req.domain, severity=severity).inc()

    scored_at = datetime.now(UTC).isoformat()

    # Track for dashboard
    entry = {
        "ts": scored_at,
        "score": round(anomaly_score, 4),
        "label": anomaly_label,
        "domain": req.domain,
        "features": {k: round(v, 4) for k, v in req.features.items()},
    }
    with _lock:
        _score_events.append(entry)
        if anomaly_label != "normal":
            _recent_alerts.append(
                {
                    "alert_time": scored_at,
                    "entity": req.raw_event.get("machine_id") or req.raw_event.get("account_id") or "unknown",
                    "anomaly_score": round(anomaly_score, 4),
                    "anomaly_label": anomaly_label,
                    "reason_codes": reason_codes,
                }
            )

    return ScoreResponse(
        anomaly_score=round(anomaly_score, 4),
        anomaly_label=anomaly_label,
        reason_codes=reason_codes,
        contributing_factors={k: round(v, 4) for k, v in req.features.items()},
        model_version=model.version(),
        scored_at=scored_at,
    )


@app.get("/status")
async def status():
    """Aggregated metrics for the dashboard."""
    now = time.time()
    with _lock:
        events = list(_score_events)
        alerts = list(_recent_alerts)

    # Compute metrics over recent window
    cutoff_30s = now - 30
    cutoff_5m = now - 300
    recent_30s = [e for e in events if _iso_to_ts(e["ts"]) > cutoff_30s]
    recent_5m = [e for e in events if _iso_to_ts(e["ts"]) > cutoff_5m]

    total_30s = len(recent_30s)
    total_5m = len(recent_5m)
    anomalies_5m = sum(1 for e in recent_5m if e["label"] != "normal")

    model_version = "none"
    domain = settings.domain_mode.value
    if domain in _models:
        model_version = _models[domain].version()

    return {
        "eventsPerSecond": round(total_30s / 30.0, 2) if total_30s else 0,
        "anomalyRate": round(anomalies_5m / total_5m, 4) if total_5m else 0,
        "totalAnomalies": anomalies_5m,
        "totalEvents": total_5m,
        "consumerLag": 0,
        "modelVersion": model_version,
        "networkMode": settings.network_mode.value,
        "domainMode": domain,
        "recentAlerts": alerts[-20:][::-1],
    }


@app.get("/scores/recent")
async def scores_recent(minutes: int = 5):
    """Return recent scored events for time-series charts."""
    cutoff = time.time() - (minutes * 60)
    with _lock:
        events = [e for e in _score_events if _iso_to_ts(e["ts"]) > cutoff]
    return events


@app.get("/scores/timeseries")
async def scores_timeseries(minutes: int = 5, bucket_seconds: int = 10):
    """Return bucketed time-series data for throughput and anomaly rate charts."""
    now = time.time()
    cutoff = now - (minutes * 60)
    with _lock:
        events = [e for e in _score_events if _iso_to_ts(e["ts"]) > cutoff]

    if not events:
        return []

    # Bucket events
    buckets: dict[int, dict] = {}
    for e in events:
        ts = _iso_to_ts(e["ts"])
        bucket_key = int(ts // bucket_seconds) * bucket_seconds
        if bucket_key not in buckets:
            buckets[bucket_key] = {"ts": bucket_key, "total": 0, "anomalies": 0, "scores": []}
        buckets[bucket_key]["total"] += 1
        buckets[bucket_key]["scores"].append(e["score"])
        if e["label"] != "normal":
            buckets[bucket_key]["anomalies"] += 1

    result = []
    for k in sorted(buckets):
        b = buckets[k]
        result.append(
            {
                "time": datetime.fromtimestamp(k, tz=UTC).isoformat(),
                "eventsPerSecond": round(b["total"] / bucket_seconds, 2),
                "anomalyRate": round(b["anomalies"] / b["total"], 4) if b["total"] else 0,
                "anomalyCount": b["anomalies"],
                "avgScore": round(sum(b["scores"]) / len(b["scores"]), 4),
                "maxScore": round(max(b["scores"]), 4),
            }
        )
    return result


def _iso_to_ts(iso: str) -> float:
    try:
        return datetime.fromisoformat(iso).timestamp()
    except Exception:
        return 0.0
