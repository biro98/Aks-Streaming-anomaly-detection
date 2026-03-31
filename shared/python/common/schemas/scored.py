"""Scored event output schema — domain-agnostic wrapper."""

from __future__ import annotations

from datetime import UTC, datetime
from typing import Any

from pydantic import BaseModel, Field


class ScoredEvent(BaseModel):
    """Result of anomaly scoring for any domain event."""

    event_id: str
    timestamp: datetime
    domain_mode: str
    anomaly_score: float = Field(..., ge=0.0, le=1.0)
    anomaly_label: str = Field(..., description="normal | anomaly | suspicious")
    reason_codes: list[str] = Field(default_factory=list)
    contributing_factors: dict[str, float] = Field(default_factory=dict)
    model_version: str = "rules-v1"
    scored_at: datetime = Field(default_factory=lambda: datetime.now(UTC))
    raw_event: dict[str, Any] | None = None
