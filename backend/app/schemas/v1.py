import uuid
from datetime import datetime
from typing import TYPE_CHECKING, Literal

from pydantic import BaseModel, Field

if TYPE_CHECKING:
    from app.core.config import TierLimits


class TierLimitsSchema(BaseModel):
    tier: Literal["free", "pro"]
    daily_render_limit: int
    max_resolution: int
    slm_unlocked: bool
    name: str = ""
    description: str = ""
    features: list[str] = Field(default_factory=list)

    @classmethod
    def from_tier_limits(cls, limits: "TierLimits") -> "TierLimitsSchema":
        """Build API schema from a resolved TierLimits dataclass."""
        return cls(
            tier=limits.tier,  # type: ignore[arg-type]
            daily_render_limit=limits.daily_render_limit,
            max_resolution=limits.max_resolution,
            slm_unlocked=limits.slm_unlocked,
            name=limits.name,
            description=limits.description,
            features=list(limits.features),
        )


class SlmModelConfigSchema(BaseModel):
    id: str = ""
    name: str = ""
    description: str = ""
    version: str
    url: str
    sha256: str
    size_bytes: int
    min_ram_mb: int
    system_prompt: str
    max_chars_per_chunk: int = 2400


class IngestConfigSchema(BaseModel):
    youtube_enabled: bool = True
    remote_notice: str | None = None
    preferred_clients: list[str] = Field(default_factory=list)


class ModeAConfigSchema(BaseModel):
    min_clip_seconds: int = 20
    max_clip_seconds: int = 45
    max_clips: int = 5
    window_step_seconds: int = 5
    hook_phrases: dict[str, float] = Field(default_factory=dict)
    trigger_words: dict[str, float] = Field(default_factory=dict)
    hook_weight: float = 0.50
    audio_weight: float = 0.30
    scene_weight: float = 0.20


class RenderConfigSchema(BaseModel):
    disabled_hardware_encoders: list[str] = Field(default_factory=list)
    prefer_gblur: bool = False
    bitrate_720p: str = "3500k"
    bitrate_1080p: str = "6000k"


class ConfigResponse(BaseModel):
    tiers: dict[Literal["free", "pro"], TierLimitsSchema]
    slm_model: SlmModelConfigSchema
    slm_models: list[SlmModelConfigSchema] = Field(default_factory=list)
    quota_reservation_ttl_seconds: int
    ingest: IngestConfigSchema
    mode_a: ModeAConfigSchema
    render: RenderConfigSchema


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


class QuotaStatusResponse(BaseModel):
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
