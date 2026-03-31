"""Train anomaly-detection models (IsolationForest) per domain and persist as joblib artefacts."""

from __future__ import annotations

import argparse
from pathlib import Path

import joblib
import numpy as np
from sklearn.ensemble import IsolationForest

ROOT = Path(__file__).resolve().parent.parent
MODELS_DIR = ROOT / "models"

MANUFACTURING_FEATURES = [
    "temperature",
    "pressure",
    "vibration",
    "flow_rate",
    "power_kw",
    "throughput",
    "temp_rolling_mean",
    "vibration_rolling_std",
]

FINANCE_FEATURES = [
    "amount",
    "tx_velocity_1h",
    "tx_velocity_24h",
    "avg_amount_30d",
    "distance_from_home_km",
    "time_since_last_tx_s",
]


def _synthetic_data(n: int, n_features: int, contamination: float, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n_normal = int(n * (1 - contamination))
    n_anomaly = n - n_normal
    normal = rng.standard_normal((n_normal, n_features))
    anomaly = rng.standard_normal((n_anomaly, n_features)) * 4 + 3
    data = np.vstack([normal, anomaly])
    rng.shuffle(data)
    return data


def train_model(
    domain: str,
    n_samples: int = 50_000,
    contamination: float = 0.05,
    seed: int = 42,
) -> Path:
    features = MANUFACTURING_FEATURES if domain == "manufacturing" else FINANCE_FEATURES
    data = _synthetic_data(n_samples, len(features), contamination, seed)

    model = IsolationForest(
        n_estimators=200,
        contamination=contamination,
        random_state=seed,
        n_jobs=-1,
    )
    model.fit(data)

    out_dir = MODELS_DIR / domain
    out_dir.mkdir(parents=True, exist_ok=True)
    out_path = out_dir / "isolation_forest.joblib"
    joblib.dump(model, out_path)
    (out_dir / "feature_names.txt").write_text("\n".join(features))
    print(f"[OK] {domain} model saved to {out_path}  ({n_samples} samples, {len(features)} features)")
    return out_path


def main() -> None:
    parser = argparse.ArgumentParser(description="Train anomaly-detection models")
    parser.add_argument("--domain", choices=["manufacturing", "finance", "all"], default="all")
    parser.add_argument("--samples", type=int, default=50_000)
    parser.add_argument("--contamination", type=float, default=0.05)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    domains = ["manufacturing", "finance"] if args.domain == "all" else [args.domain]
    for d in domains:
        train_model(d, args.samples, args.contamination, args.seed)


if __name__ == "__main__":
    main()
