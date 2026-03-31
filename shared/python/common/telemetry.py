"""Prometheus metrics shared across services."""

from __future__ import annotations

from prometheus_client import Counter, Histogram, Info

service_info = Info("service", "Service metadata")

events_ingested_total = Counter(
    "events_ingested_total",
    "Total events ingested from Event Hubs",
    ["domain_mode"],
)

events_scored_total = Counter(
    "events_scored_total",
    "Total events scored by the inference API",
    ["domain_mode", "anomaly_label"],
)

anomalies_detected_total = Counter(
    "anomalies_detected_total",
    "Total anomalies detected",
    ["domain_mode", "severity"],
)

malformed_events_total = Counter(
    "malformed_events_total",
    "Total malformed / dead-letter events",
    ["domain_mode"],
)

inference_latency_seconds = Histogram(
    "inference_latency_seconds",
    "Latency of anomaly inference calls",
    ["domain_mode"],
    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5),
)

processing_lag_seconds = Histogram(
    "processing_lag_seconds",
    "Lag between event timestamp and processing time",
    ["domain_mode"],
    buckets=(0.1, 0.5, 1, 2, 5, 10, 30, 60),
)
