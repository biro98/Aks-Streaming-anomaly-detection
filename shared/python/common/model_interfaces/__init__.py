"""Model interface abstractions — scoring protocol + loader."""

from __future__ import annotations

from abc import ABC, abstractmethod
from pathlib import Path
from typing import Any

import joblib


class AnomalyModel(ABC):
    """Protocol for any anomaly scoring model."""

    @abstractmethod
    def score(self, features: dict[str, float]) -> tuple[float, str, list[str]]:
        """Return (anomaly_score, anomaly_label, reason_codes)."""
        ...

    @abstractmethod
    def version(self) -> str: ...


class RulesModel(AnomalyModel):
    """Simple threshold-based rules engine."""

    def __init__(self, domain: str, thresholds: dict[str, float] | None = None) -> None:
        self.domain = domain
        self.thresholds = thresholds or self._default_thresholds()

    def _default_thresholds(self) -> dict[str, float]:
        if self.domain == "manufacturing":
            return {
                "vibration_norm": 0.8,
                "temp_pressure_ratio": 35.0,
                "power_throughput_ratio": 1.5,
            }
        return {
            "amount_deviation": 3.0,
            "velocity_1h": 10.0,
        }

    def score(self, features: dict[str, float]) -> tuple[float, str, list[str]]:
        reasons: list[str] = []
        max_score = 0.0
        for key, threshold in self.thresholds.items():
            val = features.get(key, 0.0)
            if val > threshold:
                severity = min(val / threshold, 1.0)
                max_score = max(max_score, severity)
                reasons.append(f"{key}={val:.3f} > {threshold}")
        label = "anomaly" if max_score > 0.7 else ("suspicious" if max_score > 0.4 else "normal")
        return max_score, label, reasons

    def version(self) -> str:
        return f"rules-v1-{self.domain}"


class MLModel(AnomalyModel):
    """Wraps a scikit-learn model loaded from a joblib artifact."""

    def __init__(self, model_path: Path, feature_names: list[str], domain: str) -> None:
        self.model: Any = joblib.load(model_path)
        self.feature_names = feature_names
        self.domain = domain
        self._version = f"iforest-v1-{domain}"

    def score(self, features: dict[str, float]) -> tuple[float, str, list[str]]:
        import numpy as np

        x = np.array([[features.get(f, 0.0) for f in self.feature_names]])
        raw_score: float = float(-self.model.decision_function(x)[0])
        normalised = max(0.0, min(1.0, (raw_score + 0.5) / 1.0))
        label = "anomaly" if normalised > 0.7 else ("suspicious" if normalised > 0.4 else "normal")

        reasons: list[str] = []
        if normalised > 0.4:
            sorted_feats = sorted(features.items(), key=lambda kv: abs(kv[1]), reverse=True)
            reasons = [f"{k}={v:.3f}" for k, v in sorted_feats[:3]]

        return normalised, label, reasons

    def version(self) -> str:
        return self._version


def load_model(domain: str, model_dir: Path | None = None) -> AnomalyModel:
    """Load the best available model for the given domain."""
    if model_dir is None:
        model_dir = Path("models") / domain

    artifact = model_dir / "isolation_forest.joblib"
    feature_file = model_dir / "feature_names.txt"

    if artifact.exists() and feature_file.exists():
        feature_names = feature_file.read_text().strip().splitlines()
        return MLModel(artifact, feature_names, domain)

    return RulesModel(domain)
