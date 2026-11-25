from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings, get_settings
from app.core.security import AuthenticatedUser, create_entitlement_token, get_current_user
from app.core.time_utils import ensure_utc
from app.db.session import get_db_session
from app.schemas.v1 import EntitlementResponse, TierLimitsSchema
from app.services.entitlement_service import resolve_user_limits

router = APIRouter(tags=["entitlement"])


@router.get("/entitlement", response_model=EntitlementResponse)
async def get_user_entitlement(
    current_user: Annotated[AuthenticatedUser, Depends(get_current_user)],
    session: Annotated[AsyncSession, Depends(get_db_session)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> EntitlementResponse:
    """Return current user's entitlement tier, limits, and signed short-lived token."""
    entitlement, effective_tier, effective_status, limits = await resolve_user_limits(
        session, current_user.user_id, settings, email=current_user.email
    )
    await session.commit()

    token, token_expires_at = create_entitlement_token(
        user_id=current_user.user_id,
        limits=limits,
        status_value=effective_status,
        settings=settings,
    )

    return EntitlementResponse(
        user_id=current_user.user_id,
        tier=effective_tier,  # type: ignore[arg-type]
        status=effective_status,
        limits=TierLimitsSchema(
            tier=limits.tier,  # type: ignore[arg-type]
            daily_render_limit=limits.daily_render_limit,
            max_resolution=limits.max_resolution,
            slm_unlocked=limits.slm_unlocked,
        ),
        expires_at=ensure_utc(entitlement.expires_at),
        entitlement_token=token,
        token_expires_at=token_expires_at,
    )
