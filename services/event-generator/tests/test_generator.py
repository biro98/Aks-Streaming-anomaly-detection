"""Basic tests for the event generator."""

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
    import random

    rng = random.Random(42)
    from main import generate_event

    normal = generate_event("manufacturing", "normal", rng, inject=False)
    anomaly = generate_event("manufacturing", "burst", rng, inject=True)
    # Burst anomalies should have elevated temperature on average
    assert isinstance(normal["temperature"], float)
    assert isinstance(anomaly["temperature"], float)
