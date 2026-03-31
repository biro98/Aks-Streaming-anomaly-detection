"""Stream consumer — reads Event Hubs, scores events, persists results."""

from __future__ import annotations

import json
import time
from datetime import UTC, datetime

import httpx
from azure.eventhub import EventHubConsumerClient
from azure.identity import DefaultAzureCredential
from azure.storage.blob import BlobServiceClient
from prometheus_client import start_http_server
from tenacity import retry, stop_after_attempt, wait_exponential

from common.config import get_settings
from common.feature_engineering import compute_finance_features, compute_manufacturing_features
from common.logging import get_logger, setup_logging
from common.schemas.finance import FinanceEvent
from common.schemas.manufacturing import ManufacturingEvent
from common.telemetry import (
    events_ingested_total,
    events_scored_total,
    inference_latency_seconds,
    malformed_events_total,
    processing_lag_seconds,
)

logger = get_logger(__name__)
settings = get_settings()


def _blob_client() -> BlobServiceClient:
    cred = DefaultAzureCredential()
    return BlobServiceClient(
        account_url=f"https://{settings.storage_account_name}.blob.core.windows.net",
        credential=cred,
    )


def _persist_blob(container: str, path: str, data: str) -> None:
    client = _blob_client()
    client.get_blob_client(container, path).upload_blob(data, overwrite=True)


def _validate_event(raw: dict) -> dict | None:
    """Validate and return the event dict, or None for malformed."""
    domain = settings.domain_mode.value
    try:
        if domain == "manufacturing":
            ManufacturingEvent(**raw)
        else:
            FinanceEvent(**raw)
        return raw
    except Exception:
        return None


def _compute_features(event: dict) -> dict[str, float]:
    domain = settings.domain_mode.value
    if domain == "manufacturing":
        return compute_manufacturing_features(event)
    return compute_finance_features(event)


@retry(stop=stop_after_attempt(3), wait=wait_exponential(multiplier=0.5, max=5))
def _call_inference(features: dict[str, float], raw_event: dict) -> dict:
    with httpx.Client(timeout=5.0) as client:
        resp = client.post(
            f"{settings.inference_api_url}/score",
            json={"features": features, "raw_event": raw_event, "domain": settings.domain_mode.value},
        )
        resp.raise_for_status()
        return resp.json()


def _process_event(raw_json: str) -> None:
    domain = settings.domain_mode.value
    try:
        raw = json.loads(raw_json)
    except json.JSONDecodeError:
        malformed_events_total.labels(domain_mode=domain).inc()
        _persist_blob(settings.storage_container_dlq, f"dlq/{datetime.now(UTC).isoformat()}.json", raw_json)
        return

    validated = _validate_event(raw)
    if validated is None:
        malformed_events_total.labels(domain_mode=domain).inc()
        _persist_blob(settings.storage_container_dlq, f"dlq/{datetime.now(UTC).isoformat()}.json", raw_json)
        return

    events_ingested_total.labels(domain_mode=domain).inc()

    # Compute lag
    event_ts = raw.get("timestamp")
    if event_ts:
        try:
            et = datetime.fromisoformat(event_ts)
            lag = (datetime.now(UTC) - et).total_seconds()
            processing_lag_seconds.labels(domain_mode=domain).observe(max(lag, 0))
        except Exception:
            pass

    features = _compute_features(validated)

    # Score
    start = time.monotonic()
    try:
        result = _call_inference(features, validated)
        latency = time.monotonic() - start
        inference_latency_seconds.labels(domain_mode=domain).observe(latency)
        label = result.get("anomaly_label", "normal")
        events_scored_total.labels(domain_mode=domain, anomaly_label=label).inc()
    except Exception:
        logger.exception("inference_call_failed")
        result = {"anomaly_label": "error", "anomaly_score": -1}

    # Persist raw
    ts = datetime.now(UTC).strftime("%Y/%m/%d/%H")
    _persist_blob(settings.storage_container_raw, f"{ts}/{raw.get('timestamp', 'unknown')}.json", json.dumps(raw))

    # Persist scored
    scored_payload = {**raw, **result, "features": features}
    _persist_blob(
        settings.storage_container_scored, f"{ts}/{raw.get('timestamp', 'unknown')}.json", json.dumps(scored_payload)
    )

    # Forward anomalies to alerting service
    if result.get("anomaly_label", "normal") != "normal":
        try:
            with httpx.Client(timeout=3.0) as client:
                client.post("http://alerting-service:8082", json=scored_payload)
        except Exception:
            logger.warning("alerting_service_unreachable")


def on_event(partition_context, event):
    if event:
        _process_event(event.body_as_str())
        partition_context.update_checkpoint(event)


def main() -> None:
    setup_logging(settings.log_level, settings.log_format)
    logger.info("starting_stream_consumer", domain=settings.domain_mode.value)

    # Prometheus metrics server
    start_http_server(port=8080)

    fqdn = f"{settings.eventhub_namespace}.servicebus.windows.net"
    credential = DefaultAzureCredential()

    client = EventHubConsumerClient(
        fully_qualified_namespace=fqdn,
        eventhub_name=settings.eventhub_name,
        consumer_group=settings.eventhub_consumer_group,
        credential=credential,
    )

    logger.info("consumer_listening")
    with client:
        client.receive(on_event=on_event, starting_position="-1")


if __name__ == "__main__":
    main()
