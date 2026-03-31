"""Manufacturing telemetry event schema."""

from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel, Field


class ManufacturingEvent(BaseModel):
    """A single manufacturing telemetry reading."""

    timestamp: datetime
    plant_id: str
    line_id: str
    machine_id: str
    temperature: float = Field(..., description="Celsius")
    pressure: float = Field(..., description="Bar")
    vibration: float = Field(..., description="mm/s RMS")
    flow_rate: float = Field(..., description="L/min")
    power_kw: float = Field(..., ge=0)
    throughput: float = Field(..., ge=0, description="Units/hr")
    machine_state: str = Field(..., description="running | idle | maintenance | error")

    # optional quality fields
    defect_rate: float | None = None
    coolant_level: float | None = None
