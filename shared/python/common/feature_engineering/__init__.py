"""Lightweight feature engineering helpers per domain."""

from __future__ import annotations

from typing import Any


def compute_manufacturing_features(event: dict[str, Any]) -> dict[str, float]:
    """Derive scoring features from a manufacturing event."""
    features: dict[str, float] = {}
    features["temp_pressure_ratio"] = event.get("temperature", 0) / max(event.get("pressure", 1), 0.01)
    features["vibration_norm"] = event.get("vibration", 0) / 10.0
    features["power_throughput_ratio"] = event.get("power_kw", 0) / max(event.get("throughput", 1), 0.01)
    features["flow_deviation"] = abs(event.get("flow_rate", 50) - 50) / 50.0
    return features


def compute_finance_features(event: dict[str, Any]) -> dict[str, float]:
    """Derive scoring features from a finance event."""
    features: dict[str, float] = {}
    amount = event.get("amount", 0)
    avg_30d = event.get("avg_amount_30d") or amount
    features["amount_deviation"] = abs(amount - avg_30d) / max(avg_30d, 0.01)
    features["velocity_1h"] = float(event.get("txn_count_1h", 0))
    features["velocity_24h"] = float(event.get("txn_count_24h", 0))
    features["card_not_present"] = 0.0 if event.get("card_present", False) else 1.0
    features["prior_fraud"] = 1.0 if event.get("prior_fraud_flag", False) else 0.0
    return features
