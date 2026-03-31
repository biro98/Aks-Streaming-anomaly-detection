"""Financial transaction event schema."""

from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel, Field


class FinanceEvent(BaseModel):
    """A single financial transaction event."""

    timestamp: datetime
    transaction_id: str
    account_id: str
    merchant_id: str
    country: str = Field(..., min_length=2, max_length=3)
    currency: str = Field(..., min_length=3, max_length=3)
    amount: float
    transaction_type: str = Field(..., description="purchase | refund | transfer | withdrawal")
    payment_channel: str = Field(..., description="online | pos | atm | mobile")
    device_id: str | None = None
    card_present: bool = False

    # velocity / risk
    txn_count_1h: int = Field(default=0, ge=0, description="Transactions in last hour")
    txn_count_24h: int = Field(default=0, ge=0, description="Transactions in last 24h")
    avg_amount_30d: float | None = None
    prior_fraud_flag: bool = False
