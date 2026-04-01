"""Train anomaly-detection models (IsolationForest) per domain and persist as joblib artefacts.

Supports local file output and optional upload to Azure Blob Storage for
versioned model management.  Each training run produces a version tag of the
form ``v<YYYYMMDDTHHMMSS>-<short-git-sha>`` which is written into a
``VERSION`` file alongside the model artefact.
"""

from __future__ import annotations

import argparse
import subprocess
from datetime import UTC, datetime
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


def _git_short_sha() -> str:
    try:
        return subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], text=True).strip()
    except Exception:
        return "unknown"


def _make_version_tag() -> str:
    ts = datetime.now(UTC).strftime("%Y%m%dT%H%M%S")
    sha = _git_short_sha()
    return f"v{ts}-{sha}"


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
    version: str | None = None,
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

    ver = version or _make_version_tag()

    out_dir = MODELS_DIR / domain
    out_dir.mkdir(parents=True, exist_ok=True)
    out_path = out_dir / "isolation_forest.joblib"
    joblib.dump(model, out_path)
    (out_dir / "feature_names.txt").write_text("\n".join(features))
    (out_dir / "VERSION").write_text(ver)
    print(f"[OK] {domain} model saved to {out_path}  (version={ver}, {n_samples} samples, {len(features)} features)")
    return out_path


def _upload_to_blob(domain: str, version: str, storage_account: str, container: str = "models") -> None:
    """Upload trained model artefacts to Azure Blob Storage."""
    from azure.identity import DefaultAzureCredential
    from azure.storage.blob import BlobServiceClient

    credential = DefaultAzureCredential()
    client = BlobServiceClient(
        account_url=f"https://{storage_account}.blob.core.windows.net",
        credential=credential,
    )

    model_dir = MODELS_DIR / domain
    for fpath in (model_dir / "isolation_forest.joblib", model_dir / "feature_names.txt", model_dir / "VERSION"):
        if not fpath.exists():
            continue
        # Upload to versioned path and also overwrite "latest"
        for prefix in (f"{domain}/{version}", f"{domain}/latest"):
            blob_path = f"{prefix}/{fpath.name}"
            client.get_blob_client(container, blob_path).upload_blob(fpath.read_bytes(), overwrite=True)
            print(f"  -> uploaded {blob_path}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Train anomaly-detection models")
    parser.add_argument("--domain", choices=["manufacturing", "finance", "all"], default="all")
    parser.add_argument("--samples", type=int, default=50_000)
    parser.add_argument("--contamination", type=float, default=0.05)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--upload", action="store_true", help="Upload models to Azure Blob Storage")
    parser.add_argument("--storage-account", default="", help="Azure Storage account name (required with --upload)")
    parser.add_argument("--container", default="models", help="Blob container for model artefacts")
    args = parser.parse_args()

    version = _make_version_tag()
    domains = ["manufacturing", "finance"] if args.domain == "all" else [args.domain]
    for d in domains:
        train_model(d, args.samples, args.contamination, args.seed, version=version)
        if args.upload:
            if not args.storage_account:
                parser.error("--storage-account is required when --upload is set")
            _upload_to_blob(d, version, args.storage_account, args.container)

    print(f"\nModel version: {version}")


if __name__ == "__main__":
    main()
