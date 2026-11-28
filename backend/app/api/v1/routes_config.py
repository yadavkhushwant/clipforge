from typing import Annotated

from fastapi import APIRouter, Depends

from app.core.config import Settings, get_settings
from app.schemas.v1 import (
    ConfigResponse,
    IngestConfigSchema,
    ModeAConfigSchema,
    RenderConfigSchema,
    SlmModelConfigSchema,
    TierLimitsSchema,
)

router = APIRouter(tags=["config"])


@router.get("/config", response_model=ConfigResponse)
async def get_remote_config(
    settings: Annotated[Settings, Depends(get_settings)],
) -> ConfigResponse:
    """Return config-driven tier limits, ingest controls, Mode A/B tuning, and render rules."""
    free_limits = settings.get_tier_limits("free")
    pro_limits = settings.get_tier_limits("pro")
    return ConfigResponse(
        tiers={
            "free": TierLimitsSchema(
                tier="free",
                daily_render_limit=free_limits.daily_render_limit,
                max_resolution=free_limits.max_resolution,
                slm_unlocked=free_limits.slm_unlocked,
            ),
            "pro": TierLimitsSchema(
                tier="pro",
                daily_render_limit=pro_limits.daily_render_limit,
                max_resolution=pro_limits.max_resolution,
                slm_unlocked=pro_limits.slm_unlocked,
            ),
        },
        slm_model=SlmModelConfigSchema(
            version=settings.slm_model_version,
            url=settings.slm_model_url,
            sha256=settings.slm_model_sha256,
            size_bytes=settings.slm_model_size_bytes,
            min_ram_mb=settings.slm_min_ram_mb,
            system_prompt=settings.slm_system_prompt,
            max_chars_per_chunk=settings.slm_max_chars_per_chunk,
        ),
        quota_reservation_ttl_seconds=settings.quota_reservation_ttl_seconds,
        ingest=IngestConfigSchema(
            youtube_enabled=settings.ingest_youtube_enabled,
            remote_notice=settings.ingest_remote_notice or None,
            preferred_clients=settings.ingest_preferred_clients,
        ),
        mode_a=ModeAConfigSchema(
            min_clip_seconds=settings.mode_a_min_clip_seconds,
            max_clip_seconds=settings.mode_a_max_clip_seconds,
            max_clips=settings.mode_a_max_clips,
            window_step_seconds=settings.mode_a_window_step_seconds,
            hook_phrases=settings.mode_a_hook_phrases,
            trigger_words=settings.mode_a_trigger_words,
            hook_weight=settings.mode_a_hook_weight,
            audio_weight=settings.mode_a_audio_weight,
            scene_weight=settings.mode_a_scene_weight,
        ),
        render=RenderConfigSchema(
            disabled_hardware_encoders=settings.render_disabled_hardware_encoders,
            prefer_gblur=settings.render_prefer_gblur,
            bitrate_720p=settings.render_bitrate_720p,
            bitrate_1080p=settings.render_bitrate_1080p,
        ),
    )
