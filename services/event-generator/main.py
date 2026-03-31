"""Event generator — produces synthetic events to Azure Event Hubs."""

from __future__ import annotations

import json
import random
import time
import uuid
from datetime import UTC, datetime

import typer
from azure.eventhub import EventData, EventHubProducerClient
from azure.identity import DefaultAzureCredential

from common.config import get_settings
from common.logging import get_logger, setup_logging
from common.telemetry import events_ingested_total

app = typer.Typer(pretty_exceptions_enable=False)
logger = get_logger(__name__)


# ─── Manufacturing event generation ──────────────────
def _manufacturing_normal(rng: random.Random) -> dict:
    return {
        "timestamp": datetime.now(UTC).isoformat(),
        "plant_id": f"plant-{rng.randint(1, 3)}",
        "line_id": f"line-{rng.randint(1, 5)}",
        "machine_id": f"mc-{rng.randint(1, 20):03d}",
        "temperature": round(rng.gauss(75, 5), 2),
        "pressure": round(rng.gauss(3.0, 0.3), 2),
        "vibration": round(rng.gauss(2.5, 0.5), 2),
        "flow_rate": round(rng.gauss(50, 3), 2),
        "power_kw": round(rng.gauss(120, 10), 2),
        "throughput": round(rng.gauss(200, 15), 2),
        "machine_state": rng.choice(["running", "running", "running", "idle"]),
    }


def _manufacturing_anomaly(rng: random.Random, profile: str) -> dict:
    event = _manufacturing_normal(rng)
    if profile in ("burst", "incident-replay"):
        event["temperature"] = round(rng.gauss(130, 15), 2)
        event["vibration"] = round(rng.gauss(12, 3), 2)
    elif profile == "drift":
        event["throughput"] = round(rng.gauss(80, 20), 2)
        event["power_kw"] = round(rng.gauss(200, 20), 2)
    elif profile == "noisy":
        if rng.random() < 0.3:
            event["vibration"] = round(rng.gauss(15, 5), 2)
        if rng.random() < 0.1:
            event.pop("flow_rate", None)  # missing value
    return event


# ─── Finance event generation ────────────────────────
def _finance_normal(rng: random.Random) -> dict:
    return {
        "timestamp": datetime.now(UTC).isoformat(),
        "transaction_id": str(uuid.uuid4()),
        "account_id": f"acct-{rng.randint(1000, 9999)}",
        "merchant_id": f"merch-{rng.randint(100, 500)}",
        "country": rng.choice(["US", "GB", "DE", "FR", "JP"]),
        "currency": rng.choice(["USD", "GBP", "EUR", "JPY"]),
        "amount": round(rng.gauss(85, 40), 2),
        "transaction_type": rng.choice(["purchase", "purchase", "transfer", "refund"]),
        "payment_channel": rng.choice(["online", "pos", "mobile"]),
        "device_id": f"dev-{rng.randint(1, 200):04d}",
        "card_present": rng.choice([True, True, False]),
        "txn_count_1h": rng.randint(0, 3),
        "txn_count_24h": rng.randint(1, 10),
        "avg_amount_30d": round(rng.gauss(90, 30), 2),
        "prior_fraud_flag": False,
    }


def _finance_anomaly(rng: random.Random, profile: str) -> dict:
    event = _finance_normal(rng)
    if profile in ("burst", "incident-replay"):
        event["amount"] = round(rng.gauss(5000, 1500), 2)
        event["txn_count_1h"] = rng.randint(15, 40)
    elif profile == "drift":
        event["amount"] = round(rng.gauss(300, 80), 2)
        event["country"] = rng.choice(["NG", "RU", "CN"])
    elif profile == "noisy":
        if rng.random() < 0.2:
            event["prior_fraud_flag"] = True
            event["txn_count_1h"] = rng.randint(8, 20)
    return event


def generate_event(domain: str, profile: str, rng: random.Random, inject: bool) -> dict:
    if domain == "manufacturing":
        return _manufacturing_anomaly(rng, profile) if inject else _manufacturing_normal(rng)
    return _finance_anomaly(rng, profile) if inject else _finance_normal(rng)


@app.command()
def run(
    rate: int = typer.Option(None, help="Events per second (overrides SETTINGS)"),
    seed: int = typer.Option(42, help="Random seed for reproducibility"),
    dry_run: bool = typer.Option(False, help="Print events to stdout instead of sending"),
    max_events: int = typer.Option(0, help="Stop after N events (0 = infinite)"),
) -> None:
    """Generate and send synthetic events to Event Hubs."""
    settings = get_settings()
    setup_logging(settings.log_level, settings.log_format)

    eps = rate or settings.event_generator_rate
    domain = settings.domain_mode.value
    profile = settings.anomaly_profile.value
    rng = random.Random(seed)

    logger.info("starting_event_generator", domain=domain, profile=profile, rate=eps, dry_run=dry_run)

    producer = None
    if not dry_run:
        fqdn = f"{settings.eventhub_namespace}.servicebus.windows.net"
        credential = DefaultAzureCredential()
        producer = EventHubProducerClient(
            fully_qualified_namespace=fqdn,
            eventhub_name=settings.eventhub_name,
            credential=credential,
        )

    count = 0
    try:
        while True:
            inject_anomaly = rng.random() < 0.08  # ~8 % anomaly rate
            event = generate_event(domain, profile, rng, inject_anomaly)
            payload = json.dumps(event)

            if dry_run:
                print(payload)
            else:
                assert producer is not None
                batch = producer.create_batch()
                batch.add(EventData(payload))
                producer.send_batch(batch)

            events_ingested_total.labels(domain_mode=domain).inc()
            count += 1

            if max_events and count >= max_events:
                break
            time.sleep(1.0 / eps)
    except KeyboardInterrupt:
        logger.info("generator_stopped", events_sent=count)
    finally:
        if producer:
            producer.close()


if __name__ == "__main__":
    app()
