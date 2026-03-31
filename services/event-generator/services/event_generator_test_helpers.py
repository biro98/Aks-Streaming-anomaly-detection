"""Test helpers for event generator."""

import random
import sys
from pathlib import Path

# Ensure the service module is importable
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from main import generate_event


def generate_events_batch(domain: str, profile: str, count: int = 10, seed: int = 42) -> list[dict]:
    rng = random.Random(seed)
    return [generate_event(domain, profile, rng, inject=False) for _ in range(count)]
