"""Centralised configuration via Pydantic Settings.

All services inherit from ``Settings``.  Values resolve from environment
variables → .env file → defaults, in that order.
"""

from __future__ import annotations

from enum import StrEnum
from functools import lru_cache

from pydantic import Field
from pydantic_settings import BaseSettings


class NetworkMode(StrEnum):
    PUBLIC = "public"
    PRIVATE = "private"


class DomainMode(StrEnum):
    MANUFACTURING = "manufacturing"
    FINANCE = "finance"


class AnomalyProfile(StrEnum):
    NORMAL = "normal"
    BURST = "burst"
    DRIFT = "drift"
    NOISY = "noisy"
    INCIDENT_REPLAY = "incident-replay"


class Settings(BaseSettings):
    """Root settings shared by every service."""

    # deployment
    environment: str = "dev"
    network_mode: NetworkMode = NetworkMode.PUBLIC
    domain_mode: DomainMode = DomainMode.MANUFACTURING

    # azure
    azure_subscription_id: str = ""
    azure_tenant_id: str = ""
    azure_client_id: str = ""

    # event hubs
    eventhub_namespace: str = ""
    eventhub_name: str = "events"
    eventhub_consumer_group: str = "$Default"

    # storage
    storage_account_name: str = ""
    storage_container_raw: str = "raw-events"
    storage_container_scored: str = "scored-events"
    storage_container_dlq: str = "dead-letter"

    # key vault
    keyvault_name: str = ""

    # acr
    acr_login_server: str = ""

    # services
    inference_api_url: str = "http://anomaly-inference-api:8000"
    event_generator_rate: int = Field(default=10, ge=1)
    anomaly_profile: AnomalyProfile = AnomalyProfile.NORMAL

    # alerting
    alerting_webhook_url: str = ""

    # observability
    log_level: str = "INFO"
    log_format: str = "json"
    appinsights_connection_string: str = ""

    model_config = {"env_file": ".env", "env_file_encoding": "utf-8", "extra": "ignore"}


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()
