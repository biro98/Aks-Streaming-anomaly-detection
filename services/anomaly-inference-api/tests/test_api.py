"""Tests for the anomaly inference API."""

from fastapi.testclient import TestClient


def test_health():
    from main import app

    with TestClient(app) as client:
        resp = client.get("/health")
        assert resp.status_code == 200
        assert resp.json()["status"] == "ok"


def test_score_manufacturing():
    from main import app

    with TestClient(app) as client:
        resp = client.post(
            "/score",
            json={
                "features": {
                    "vibration_norm": 0.9,
                    "temp_pressure_ratio": 20.0,
                    "power_throughput_ratio": 6.0,
                    "flow_deviation": 0.1,
                },
                "domain": "manufacturing",
            },
        )
        assert resp.status_code == 200
        body = resp.json()
        assert "anomaly_score" in body
        assert "anomaly_label" in body
        assert body["anomaly_label"] in ("normal", "suspicious", "anomaly")


def test_score_finance():
    from main import app

    with TestClient(app) as client:
        resp = client.post(
            "/score",
            json={
                "features": {
                    "amount_deviation": 4.0,
                    "velocity_1h": 15.0,
                    "velocity_24h": 5.0,
                    "card_not_present": 1.0,
                    "prior_fraud": 0.0,
                },
                "domain": "finance",
            },
        )
        assert resp.status_code == 200
        body = resp.json()
        assert body["anomaly_label"] in ("normal", "suspicious", "anomaly")


def test_ready():
    from main import app

    with TestClient(app) as client:
        resp = client.get("/ready")
        assert resp.status_code == 200
        body = resp.json()
        assert body["status"] == "ready"
        assert "models" in body


def test_status():
    from main import app

    with TestClient(app) as client:
        # Score an event first so status has data
        client.post(
            "/score",
            json={
                "features": {
                    "vibration_norm": 0.5,
                    "temp_pressure_ratio": 10.0,
                    "power_throughput_ratio": 3.0,
                    "flow_deviation": 0.1,
                },
                "domain": "manufacturing",
            },
        )
        resp = client.get("/status")
        assert resp.status_code == 200
        body = resp.json()
        assert "eventsPerSecond" in body
        assert "anomalyRate" in body
        assert "totalAnomalies" in body
        assert "modelVersion" in body
        assert "domainMode" in body


def test_scores_recent():
    from main import app

    with TestClient(app) as client:
        client.post(
            "/score",
            json={
                "features": {
                    "vibration_norm": 0.5,
                    "temp_pressure_ratio": 10.0,
                    "power_throughput_ratio": 3.0,
                    "flow_deviation": 0.1,
                },
                "domain": "manufacturing",
            },
        )
        resp = client.get("/scores/recent?minutes=5")
        assert resp.status_code == 200
        events = resp.json()
        assert isinstance(events, list)
        assert len(events) >= 1
        assert "ts" in events[0]
        assert "score" in events[0]


def test_scores_timeseries():
    from main import app

    with TestClient(app) as client:
        client.post(
            "/score",
            json={
                "features": {
                    "vibration_norm": 0.5,
                    "temp_pressure_ratio": 10.0,
                    "power_throughput_ratio": 3.0,
                    "flow_deviation": 0.1,
                },
                "domain": "manufacturing",
            },
        )
        resp = client.get("/scores/timeseries?minutes=5&bucket_seconds=10")
        assert resp.status_code == 200
        buckets = resp.json()
        assert isinstance(buckets, list)
        assert len(buckets) >= 1
        assert "eventsPerSecond" in buckets[0]
        assert "anomalyRate" in buckets[0]


def test_score_unknown_domain():
    from main import app

    with TestClient(app) as client:
        resp = client.post(
            "/score",
            json={"features": {"x": 1.0}, "domain": "nonexistent"},
        )
        assert resp.status_code == 400
