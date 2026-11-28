import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field


class TierLimitsSchema(BaseModel):
    tier: Literal["free", "pro"]
    daily_render_limit: int
    max_resolution: int
    slm_unlocked: bool


class SlmModelConfigSchema(BaseModel):
    version: str
    url: str
    sha256: str
    size_bytes: int
    min_ram_mb: int


class ConfigResponse(BaseModel):
    tiers: dict[Literal["free", "pro"], TierLimitsSchema]
    slm_model: SlmModelConfigSchema
    quota_reservation_ttl_seconds: int


class EntitlementResponse(BaseModel):
    user_id: uuid.UUID
    tier: Literal["free", "pro"]
    status: str
    limits: TierLimitsSchema
    expires_at: datetime | None
    entitlement_token: str
    token_expires_at: datetime


class QuotaReserveRequest(BaseModel):
    idempotency_key: str = Field(min_length=1, max_length=128)
    clip_count: int = Field(default=1, ge=1, le=10)


class QuotaReserveResponse(BaseModel):
    reservation_id: uuid.UUID
    status: Literal["reserved", "committed"]
    daily_limit: int
    used_count: int
    reserved_count: int
    remaining: int
    expires_at: datetime


class QuotaCommitRequest(BaseModel):
    reservation_id: uuid.UUID


class QuotaCommitResponse(BaseModel):
    reservation_id: uuid.UUID
    status: Literal["committed"]
    daily_limit: int
    used_count: int
    remaining: int
    committed_at: datetime


class QuotaReleaseRequest(BaseModel):
    reservation_id: uuid.UUID


class QuotaReleaseResponse(BaseModel):
    reservation_id: uuid.UUID
    status: Literal["released", "expired"]
    daily_limit: int
    used_count: int
    reserved_count: int
    remaining: int


class RevenueCatEvent(BaseModel):
    id: str
    type: str
    app_user_id: str
    product_id: str | None = None
    expiration_at_ms: int | None = None


class RevenueCatWebhookPayload(BaseModel):
    event: RevenueCatEvent


class WebhookAckResponse(BaseModel):
    status: Literal["ok", "ignored"]
    user_id: uuid.UUID | None = None
    tier: str | None = None
