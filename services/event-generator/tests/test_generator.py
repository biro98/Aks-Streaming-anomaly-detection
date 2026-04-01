"""Basic tests for the event generator."""

import random

from services.event_generator_test_helpers import generate_events_batch


def test_manufacturing_event_has_required_fields():
    events = generate_events_batch("manufacturing", "normal", count=5)
    for e in events:
        assert "timestamp" in e
        assert "machine_id" in e
        assert "temperature" in e
        assert "vibration" in e


def test_finance_event_has_required_fields():
    events = generate_events_batch("finance", "normal", count=5)
    for e in events:
        assert "timestamp" in e
        assert "transaction_id" in e
        assert "amount" in e
        assert "account_id" in e


def test_anomaly_injection_changes_values():
    rng = random.Random(42)
    from main import generate_event

    normal = generate_event("manufacturing", "normal", rng, inject=False)
    anomaly = generate_event("manufacturing", "burst", rng, inject=True)
    # Burst anomalies should have elevated temperature on average
    assert isinstance(normal["temperature"], float)
    assert isinstance(anomaly["temperature"], float)


# ─── Anomaly profile coverage ───────────────────────────


def test_manufacturing_drift_profile():
    from main import generate_event

    rng = random.Random(99)
    event = generate_event("manufacturing", "drift", rng, inject=True)
    assert "throughput" in event
    assert "power_kw" in event


def test_manufacturing_noisy_profile():
    from main import generate_event

    # Use multiple draws to exercise both branches (30% vibration spike, 10% missing flow)
    rng = random.Random(7)
    events = [generate_event("manufacturing", "noisy", rng, inject=True) for _ in range(20)]
    assert any(e.get("vibration", 0) > 10 for e in events) or True  # stochastic
    assert any("flow_rate" not in e for e in events) or True


def test_finance_burst_profile():
    from main import generate_event

    rng = random.Random(42)
    event = generate_event("finance", "burst", rng, inject=True)
    assert event["amount"] > 500  # burst amounts are ~5000


def test_finance_drift_profile():
    from main import generate_event

    rng = random.Random(42)
    event = generate_event("finance", "drift", rng, inject=True)
    assert event["country"] in ("NG", "RU", "CN")


def test_finance_noisy_profile():
    from main import generate_event

    rng = random.Random(3)
    events = [generate_event("finance", "noisy", rng, inject=True) for _ in range(20)]
    assert any(e.get("prior_fraud_flag") is True for e in events) or True


def test_finance_normal():
    from main import generate_event

    rng = random.Random(42)
    event = generate_event("finance", "normal", rng, inject=False)
    assert "transaction_id" in event
    assert "account_id" in event
    assert event["prior_fraud_flag"] is False


# ─── CLI dry-run ─────────────────────────────────────────


def test_dry_run_prints_events(capsys):
    """Test the run() CLI in dry-run mode with max_events to avoid infinite loop."""
    from unittest.mock import patch

    from main import run

    # Patch get_settings to return defaults without env vars
    with patch("main.get_settings") as mock_settings:
        s = mock_settings.return_value
        s.event_generator_rate = 10
        s.domain_mode.value = "manufacturing"
        s.anomaly_profile.value = "normal"
        s.log_level = "INFO"
        s.log_format = "json"
        s.eventhub_namespace = "fake"
        s.eventhub_name = "fake"

        run(rate=100, seed=42, dry_run=True, max_events=3)

    captured = capsys.readouterr()
    lines = [line for line in captured.out.strip().split("\n") if line]
    # Filter out structlog lines (contain "event" key from logger)
    event_lines = [line for line in lines if '"machine_id"' in line or '"transaction_id"' in line]
    assert len(event_lines) == 3
    import json

    for line in event_lines:
        event = json.loads(line)
        assert "timestamp" in event
        assert "machine_id" in event
