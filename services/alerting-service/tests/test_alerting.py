"""Unit tests for the alerting service."""

from __future__ import annotations

import time
from unittest.mock import MagicMock, patch


def _scored_event(label: str = "anomaly", score: float = 0.85, entity: str = "mc-001") -> dict:
    return {
        "timestamp": "2026-01-01T00:00:00+00:00",
        "machine_id": entity,
        "anomaly_score": score,
        "anomaly_label": label,
        "reason_codes": ["high_vibration"],
        "features": {"vibration_norm": 1.2},
    }


class TestProcessScoredEvent:
    @patch("main.settings")
    def test_normal_events_are_ignored(self, mock_settings: MagicMock) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        mock_settings.alerting_webhook_url = ""
        from main import process_scored_event

        # Should not raise or trigger any alert
        process_scored_event(_scored_event(label="normal", score=0.1))

    @patch("main.SINKS", [])
    @patch("main.settings")
    def test_anomaly_triggers_processing(self, mock_settings: MagicMock) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        from main import _cooldowns, process_scored_event

        _cooldowns.clear()
        # Should not raise — anomaly is processed
        process_scored_event(_scored_event(label="anomaly", score=0.85, entity="mc-unique-1"))

    @patch("main.settings")
    def test_cooldown_suppresses_duplicate_alerts(self, mock_settings: MagicMock) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        mock_settings.alerting_webhook_url = ""
        from main import _cooldowns, _is_cooled_down

        _cooldowns.clear()
        # First call — not cooled down
        assert _is_cooled_down("mc-dup") is False
        # Second call — cooled down (within 5 min window)
        assert _is_cooled_down("mc-dup") is True

    @patch("main.settings")
    def test_cooldown_expires(self, mock_settings: MagicMock) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        from main import COOLDOWN_SECONDS, _cooldowns, _is_cooled_down

        _cooldowns.clear()
        _is_cooled_down("mc-expire")
        # Simulate time passage beyond cooldown
        _cooldowns["mc-expire"] = time.time() - COOLDOWN_SECONDS - 1
        assert _is_cooled_down("mc-expire") is False


class TestLogSink:
    @patch("main.logger")
    @patch("main.settings")
    def test_log_sink_logs_alert(self, mock_settings: MagicMock, mock_logger: MagicMock) -> None:
        mock_settings.domain_mode.value = "manufacturing"
        from main import _log_sink

        alert = {"entity": "mc-001", "anomaly_score": 0.9, "anomaly_label": "anomaly"}
        _log_sink(alert)
        mock_logger.warning.assert_called_once()


class TestWebhookSink:
    @patch("main.settings")
    def test_webhook_sink_skips_when_no_url(self, mock_settings: MagicMock) -> None:
        mock_settings.alerting_webhook_url = ""
        from main import _webhook_sink

        # Should not raise when URL is empty
        _webhook_sink({"entity": "mc-001"})

    @patch("httpx.Client")
    @patch("main.settings")
    def test_webhook_sink_posts_alert(self, mock_settings: MagicMock, mock_client_cls: MagicMock) -> None:
        mock_settings.alerting_webhook_url = "https://example.com/webhook"
        mock_client = MagicMock()
        mock_client_cls.return_value.__enter__ = MagicMock(return_value=mock_client)
        mock_client_cls.return_value.__exit__ = MagicMock(return_value=False)
        from main import _webhook_sink

        alert = {"entity": "mc-001", "anomaly_score": 0.9}
        _webhook_sink(alert)
        mock_client.post.assert_called_once()
