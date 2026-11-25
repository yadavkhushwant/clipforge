from typing import Annotated

from fastapi import APIRouter, Depends

from app.core.config import Settings, get_settings
from app.schemas.v1 import ConfigResponse, SlmModelConfigSchema, TierLimitsSchema

router = APIRouter(tags=["config"])


@router.get("/config", response_model=ConfigResponse)
async def get_remote_config(
    settings: Annotated[Settings, Depends(get_settings)],
) -> ConfigResponse:
    """Return config-driven tier limits and local SLM model manifest."""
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
        ),
        quota_reservation_ttl_seconds=settings.quota_reservation_ttl_seconds,
    )
