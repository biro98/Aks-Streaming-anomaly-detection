"""Unit tests for the stream consumer event processing pipeline."""

from __future__ import annotations

import json
from datetime import UTC, datetime
from unittest.mock import MagicMock, patch

import pytest


# ─── Fixtures ────────────────────────────────────────
def _manufacturing_event() -> dict:
    return {
        "timestamp": datetime.now(UTC).isoformat(),
        "plant_id": "plant-1",
        "line_id": "line-2",
        "machine_id": "mc-001",
        "temperature": 75.0,
        "pressure": 3.0,
        "vibration": 2.5,
        "flow_rate": 50.0,
        "power_kw": 120.0,
        "throughput": 200.0,
        "machine_state": "running",
    }


def _finance_event() -> dict:
    return {
        "timestamp": datetime.now(UTC).isoformat(),
        "transaction_id": "txn-abc-123",
        "account_id": "acct-1234",
        "merchant_id": "merch-100",
        "country": "US",
        "currency": "USD",
        "amount": 85.0,
        "transaction_type": "purchase",
        "payment_channel": "online",
        "device_id": "dev-0001",
        "card_present": True,
        "txn_count_1h": 1,
        "txn_count_24h": 5,
        "avg_amount_30d": 90.0,
        "prior_fraud_flag": False,
    }


# ─── Validation tests ───────────────────────────────
class TestValidateEvent:
    @patch("main.settings")
    def test_valid_manufacturing_event(self, mock_settings: MagicMock) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        from main import _validate_event

        result = _validate_event(_manufacturing_event())
        assert result is not None

    @patch("main.settings")
    def test_valid_finance_event(self, mock_settings: MagicMock) -> None:
        mock_settings.domain_mode.value = "finance"
        from main import _validate_event

        result = _validate_event(_finance_event())
        assert result is not None

    @patch("main.settings")
    def test_invalid_event_returns_none(self, mock_settings: MagicMock) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        from main import _validate_event

        result = _validate_event({"bad": "data"})
        assert result is None


# ─── Feature computation tests ───────────────────────
class TestComputeFeatures:
    @patch("main.settings")
    def test_manufacturing_features(self, mock_settings: MagicMock) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        from main import _compute_features

        features = _compute_features(_manufacturing_event())
        assert "temp_pressure_ratio" in features
        assert "vibration_norm" in features
        assert "power_throughput_ratio" in features
        assert "flow_deviation" in features
        assert features["temp_pressure_ratio"] == pytest.approx(75.0 / 3.0, rel=1e-3)

    @patch("main.settings")
    def test_finance_features(self, mock_settings: MagicMock) -> None:
        mock_settings.domain_mode.value = "finance"
        from main import _compute_features

        features = _compute_features(_finance_event())
        assert "amount_deviation" in features
        assert "velocity_1h" in features
        assert "card_not_present" in features
        assert features["card_not_present"] == 0.0  # card_present=True


# ─── Process event tests ────────────────────────────
class TestProcessEvent:
    @patch("main._persist_blob")
    @patch("main._call_inference")
    @patch("main.settings")
    def test_malformed_json_goes_to_dlq(
        self, mock_settings: MagicMock, mock_inference: MagicMock, mock_persist: MagicMock
    ) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        mock_settings.storage_container_dlq = "dlq"
        from main import _process_event

        _process_event("not-valid-json{{{")
        mock_persist.assert_called_once()
        assert mock_persist.call_args[0][0] == "dlq"
        mock_inference.assert_not_called()

    @patch("main._persist_blob")
    @patch("main._call_inference")
    @patch("main.settings")
    def test_invalid_schema_goes_to_dlq(
        self, mock_settings: MagicMock, mock_inference: MagicMock, mock_persist: MagicMock
    ) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        mock_settings.storage_container_dlq = "dlq"
        from main import _process_event

        _process_event(json.dumps({"bad": "schema"}))
        mock_persist.assert_called_once()
        assert mock_persist.call_args[0][0] == "dlq"
        mock_inference.assert_not_called()

    @patch("main._persist_blob")
    @patch("main._call_inference")
    @patch("main.settings")
    def test_valid_event_is_scored_and_persisted(
        self, mock_settings: MagicMock, mock_inference: MagicMock, mock_persist: MagicMock
    ) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        mock_settings.inference_api_url = "http://localhost:8000"
        mock_settings.storage_container_raw = "raw"
        mock_settings.storage_container_scored = "scored"
        mock_settings.storage_container_dlq = "dlq"
        mock_inference.return_value = {
            "anomaly_score": 0.1,
            "anomaly_label": "normal",
            "reason_codes": [],
        }
        from main import _process_event

        _process_event(json.dumps(_manufacturing_event()))
        mock_inference.assert_called_once()
        # Should persist raw + scored (2 calls), NOT to DLQ
        assert mock_persist.call_count == 2
        containers = [call[0][0] for call in mock_persist.call_args_list]
        assert "raw" in containers
        assert "scored" in containers
