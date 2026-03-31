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
