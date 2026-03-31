"""Alerting service — polls scored events and emits alerts via multiple sinks."""

from __future__ import annotations

import json
import time
from collections import defaultdict
from datetime import UTC, datetime

import httpx
from prometheus_client import start_http_server

from common.config import get_settings
from common.logging import get_logger, setup_logging
from common.telemetry import anomalies_detected_total

logger = get_logger(__name__)
settings = get_settings()

# ─── Deduplication / cooldown ────────────────────────
_cooldowns: dict[str, float] = defaultdict(float)
COOLDOWN_SECONDS = 300  # 5 min cooldown per entity


def _is_cooled_down(entity_key: str) -> bool:
    now = time.time()
    if now - _cooldowns[entity_key] < COOLDOWN_SECONDS:
        return True
    _cooldowns[entity_key] = now
    return False


# ─── Alert sinks ────────────────────────────────────
def _log_sink(alert: dict) -> None:
    logger.warning("alert_triggered", **alert)


def _webhook_sink(alert: dict) -> None:
    url = settings.alerting_webhook_url
    if not url:
        return
    try:
        with httpx.Client(timeout=10.0) as client:
            client.post(url, json=alert)
    except Exception:
        logger.exception("webhook_sink_failed", url=url)


SINKS = [_log_sink, _webhook_sink]


def process_scored_event(scored: dict) -> None:
    """Evaluate a scored event and emit alerts if needed."""
    score = scored.get("anomaly_score", 0)
    label = scored.get("anomaly_label", "normal")

    if label == "normal":
        return

    # Determine entity key for dedup
    entity_key = scored.get("machine_id") or scored.get("account_id") or "unknown"
    if _is_cooled_down(entity_key):
        logger.debug("alert_suppressed_cooldown", entity=entity_key)
        return

    alert = {
        "alert_time": datetime.now(UTC).isoformat(),
        "entity": entity_key,
        "anomaly_score": score,
        "anomaly_label": label,
        "reason_codes": scored.get("reason_codes", []),
        "domain": settings.domain_mode.value,
        "event_timestamp": scored.get("timestamp"),
    }

    for sink in SINKS:
        sink(alert)

    severity = "high" if score > 0.7 else "medium"
    anomalies_detected_total.labels(domain_mode=settings.domain_mode.value, severity=severity).inc()


def main() -> None:
    """HTTP server that receives scored events as JSON POST requests."""
    setup_logging(settings.log_level, settings.log_format)
    logger.info("starting_alerting_service", domain=settings.domain_mode.value)
    start_http_server(port=8081)

    from http.server import BaseHTTPRequestHandler, HTTPServer

    class AlertHandler(BaseHTTPRequestHandler):
        def do_POST(self) -> None:
            length = int(self.headers.get("Content-Length", 0))
            body = self.rfile.read(length)
            try:
                scored = json.loads(body)
                process_scored_event(scored)
                self.send_response(200)
            except json.JSONDecodeError:
                logger.warning("malformed_alert_input", body=body[:200])
                self.send_response(400)
            self.end_headers()

        def do_GET(self) -> None:
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"ok")

        def log_message(self, format: str, *args: object) -> None:
            pass  # suppress default access logs

    server = HTTPServer(("0.0.0.0", 8082), AlertHandler)
    logger.info("alert_http_server_listening", port=8082)
    server.serve_forever()


if __name__ == "__main__":
    main()
