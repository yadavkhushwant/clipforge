from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings, get_settings
from app.core.security import AuthenticatedUser, get_current_user
from app.db.session import get_db_session
from app.schemas.v1 import (
    QuotaCommitRequest,
    QuotaCommitResponse,
    QuotaReleaseRequest,
    QuotaReleaseResponse,
    QuotaReserveRequest,
    QuotaReserveResponse,
    QuotaStatusResponse,
)
from app.services.quota_service import commit_quota, get_quota_status, release_quota, reserve_quota

router = APIRouter(prefix="/quota", tags=["quota"])


@router.get("/status", response_model=QuotaStatusResponse)
async def read_quota_status(
    current_user: Annotated[AuthenticatedUser, Depends(get_current_user)],
    session: Annotated[AsyncSession, Depends(get_db_session)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> QuotaStatusResponse:
    """Return today's used and remaining export quota for the signed-in user."""
    return await get_quota_status(
        session=session,
        user_id=current_user.user_id,
        email=current_user.email,
        settings=settings,
    )


@router.post("/reserve", response_model=QuotaReserveResponse)
async def reserve_render_quota(
    body: QuotaReserveRequest,
    current_user: Annotated[AuthenticatedUser, Depends(get_current_user)],
    session: Annotated[AsyncSession, Depends(get_db_session)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> QuotaReserveResponse:
    """Reserve daily render quota before starting an on-device render job."""
    return await reserve_quota(
        session=session,
        user_id=current_user.user_id,
        email=current_user.email,
        idempotency_key=body.idempotency_key,
        clip_count=body.clip_count,
        settings=settings,
    )


@router.post("/commit", response_model=QuotaCommitResponse)
async def commit_render_quota(
    body: QuotaCommitRequest,
    current_user: Annotated[AuthenticatedUser, Depends(get_current_user)],
    session: Annotated[AsyncSession, Depends(get_db_session)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> QuotaCommitResponse:
    """Commit a previously reserved render quota ticket after successful render."""
    return await commit_quota(
        session=session,
        user_id=current_user.user_id,
        email=current_user.email,
        reservation_id=body.reservation_id,
        settings=settings,
    )


@router.post("/release", response_model=QuotaReleaseResponse)
async def release_render_quota(
    body: QuotaReleaseRequest,
    current_user: Annotated[AuthenticatedUser, Depends(get_current_user)],
    session: Annotated[AsyncSession, Depends(get_db_session)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> QuotaReleaseResponse:
    """Release an active reservation when an on-device render fails or is cancelled."""
    return await release_quota(
        session=session,
        user_id=current_user.user_id,
        email=current_user.email,
        reservation_id=body.reservation_id,
        settings=settings,
    )
