"""Generate sample CSV data for local testing and model training."""

from __future__ import annotations

import argparse
import csv
import random
import uuid
from datetime import UTC, datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = ROOT / "data" / "samples"


def manufacturing_row(ts: datetime, anomaly: bool) -> dict:
    base_temp = random.gauss(75.0, 3.0)
    base_vib = abs(random.gauss(0.5, 0.1))
    if anomaly:
        base_temp += random.uniform(15, 30)
        base_vib *= random.uniform(3, 6)
    return {
        "event_id": str(uuid.uuid4()),
        "timestamp": ts.isoformat(),
        "machine_id": f"machine-{random.randint(1, 10):03d}",
        "temperature": round(base_temp, 2),
        "pressure": round(random.gauss(100, 5) + (20 if anomaly else 0), 2),
        "vibration": round(base_vib, 4),
        "flow_rate": round(random.gauss(50, 2), 2),
        "power_kw": round(random.gauss(120, 10), 2),
        "throughput": round(random.gauss(95, 3), 2),
        "machine_state": random.choice(["running", "idle"]) if not anomaly else "running",
    }


def finance_row(ts: datetime, anomaly: bool) -> dict:
    amount = round(random.gauss(50, 20), 2) if not anomaly else round(random.uniform(5000, 50000), 2)
    return {
        "event_id": str(uuid.uuid4()),
        "timestamp": ts.isoformat(),
        "transaction_id": str(uuid.uuid4()),
        "account_id": f"acct-{random.randint(1, 500):04d}",
        "merchant_id": f"merch-{random.randint(1, 200):04d}",
        "amount": amount,
        "currency": "USD",
        "tx_velocity_1h": random.randint(1, 5) if not anomaly else random.randint(15, 40),
        "tx_velocity_24h": random.randint(3, 15) if not anomaly else random.randint(50, 120),
        "avg_amount_30d": round(random.gauss(55, 15), 2),
        "distance_from_home_km": round(random.gauss(5, 3), 1) if not anomaly else round(random.uniform(500, 5000), 1),
        "time_since_last_tx_s": random.randint(300, 86400) if not anomaly else random.randint(1, 30),
        "card_present": random.choice([True, False]),
    }


def generate(domain: str, n: int, anomaly_rate: float, seed: int) -> Path:
    random.seed(seed)
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    out = DATA_DIR / f"{domain}_sample.csv"
    now = datetime.now(tz=UTC)
    row_fn = manufacturing_row if domain == "manufacturing" else finance_row

    rows = []
    for i in range(n):
        ts = now - timedelta(seconds=(n - i) * 2)
        is_anom = random.random() < anomaly_rate
        rows.append(row_fn(ts, is_anom))

    with open(out, "w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)

    print(f"[OK] {domain}: {n} rows → {out}")
    return out


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate sample data CSVs")
    parser.add_argument("--domain", choices=["manufacturing", "finance", "all"], default="all")
    parser.add_argument("--rows", type=int, default=5000)
    parser.add_argument("--anomaly-rate", type=float, default=0.05)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    domains = ["manufacturing", "finance"] if args.domain == "all" else [args.domain]
    for d in domains:
        generate(d, args.rows, args.anomaly_rate, args.seed)


if __name__ == "__main__":
    main()
