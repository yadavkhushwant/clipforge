import uuid
from datetime import date, timedelta

from fastapi import HTTPException, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.logging_config import get_logger
from app.core.time_utils import ensure_utc, utc_now
from app.db.models import QuotaReservation, UsageDaily
from app.schemas.v1 import (
    QuotaCommitResponse,
    QuotaReleaseResponse,
    QuotaReserveResponse,
    QuotaStatusResponse,
)
from app.services.entitlement_service import resolve_user_limits

logger = get_logger("clipforge.quota")


async def _get_or_create_usage_daily(
    session: AsyncSession,
    user_id: uuid.UUID,
    usage_date: date,
) -> UsageDaily:
    stmt = (
        select(UsageDaily)
        .where(UsageDaily.user_id == user_id, UsageDaily.usage_date == usage_date)
        .with_for_update()
    )
    usage = (await session.execute(stmt)).scalar_one_or_none()
    if usage is None:
        usage = UsageDaily(
            user_id=user_id,
            usage_date=usage_date,
            committed_count=0,
            reserved_count=0,
        )
        session.add(usage)
        await session.flush()
    return usage


async def _expire_stale_reservations(
    session: AsyncSession,
    user_id: uuid.UUID,
    usage: UsageDaily,
    now,
) -> None:
    stmt = select(QuotaReservation).where(
        QuotaReservation.user_id == user_id,
        QuotaReservation.usage_date == usage.usage_date,
        QuotaReservation.status == "reserved",
        QuotaReservation.expires_at <= now,
    )
    stale = (await session.execute(stmt)).scalars().all()
    if not stale:
        return

    reclaimed = 0
    for item in stale:
        item.status = "expired"
        reclaimed += item.clip_count
    usage.reserved_count = max(0, usage.reserved_count - reclaimed)
    logger.info("Reclaimed %s expired quota unit(s) for user=%s", reclaimed, user_id)


async def reserve_quota(
    *,
    session: AsyncSession,
    user_id: uuid.UUID,
    email: str | None,
    idempotency_key: str,
    clip_count: int,
    settings: Settings,
) -> QuotaReserveResponse:
    """Reserve daily render quota atomically with idempotency support."""
    now = utc_now()
    _, _, _, limits = await resolve_user_limits(session, user_id, settings, email=email)

    existing_stmt = select(QuotaReservation).where(
        QuotaReservation.user_id == user_id,
        QuotaReservation.idempotency_key == idempotency_key,
    )
    existing = (await session.execute(existing_stmt)).scalar_one_or_none()
    if existing is not None:
        usage = await _get_or_create_usage_daily(session, user_id, existing.usage_date)
        if existing.status == "reserved" and ensure_utc(existing.expires_at) <= now:
            existing.status = "expired"
            usage.reserved_count = max(0, usage.reserved_count - existing.clip_count)
            await session.commit()
            logger.warning("Idempotent reserve hit expired reservation=%s", existing.id)
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Quota reservation has expired.",
            )
        if existing.status in {"expired", "released"}:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Quota reservation is '{existing.status}'.",
            )
        remaining = max(0, limits.daily_render_limit - usage.committed_count - usage.reserved_count)
        return QuotaReserveResponse(
            reservation_id=existing.id,
            status=existing.status,  # type: ignore[arg-type]
            daily_limit=limits.daily_render_limit,
            used_count=usage.committed_count,
            reserved_count=usage.reserved_count,
            remaining=remaining,
            expires_at=ensure_utc(existing.expires_at) or now,
        )

    usage_date = now.date()
    usage = await _get_or_create_usage_daily(session, user_id, usage_date)
    await _expire_stale_reservations(session, user_id, usage, now)

    projected = usage.committed_count + usage.reserved_count + clip_count
    if projected > limits.daily_render_limit:
        await session.commit()
        logger.warning(
            "Quota exceeded for user=%s tier=%s used=%s reserved=%s limit=%s",
            user_id,
            limits.tier,
            usage.committed_count,
            usage.reserved_count,
            limits.daily_render_limit,
        )
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Daily render quota exceeded.",
        )

    expires_at = now + timedelta(seconds=settings.quota_reservation_ttl_seconds)
    reservation = QuotaReservation(
        id=uuid.uuid4(),
        user_id=user_id,
        idempotency_key=idempotency_key,
        usage_date=usage_date,
        clip_count=clip_count,
        status="reserved",
        expires_at=expires_at,
    )
    session.add(reservation)
    usage.reserved_count += clip_count
    await session.commit()

    remaining = max(0, limits.daily_render_limit - usage.committed_count - usage.reserved_count)
    logger.info(
        "Reserved quota reservation=%s user=%s remaining=%s",
        reservation.id,
        user_id,
        remaining,
    )
    return QuotaReserveResponse(
        reservation_id=reservation.id,
        status="reserved",
        daily_limit=limits.daily_render_limit,
        used_count=usage.committed_count,
        reserved_count=usage.reserved_count,
        remaining=remaining,
        expires_at=expires_at,
    )


async def commit_quota(
    *,
    session: AsyncSession,
    user_id: uuid.UUID,
    email: str | None,
    reservation_id: uuid.UUID,
    settings: Settings,
) -> QuotaCommitResponse:
    """Commit a previously reserved quota ticket idempotently."""
    now = utc_now()
    _, _, _, limits = await resolve_user_limits(session, user_id, settings, email=email)

    stmt = select(QuotaReservation).where(
        QuotaReservation.id == reservation_id,
        QuotaReservation.user_id == user_id,
    )
    reservation = (await session.execute(stmt)).scalar_one_or_none()
    if reservation is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Quota reservation not found.",
        )

    usage = await _get_or_create_usage_daily(session, user_id, reservation.usage_date)

    if reservation.status == "committed":
        remaining = max(0, limits.daily_render_limit - usage.committed_count - usage.reserved_count)
        return QuotaCommitResponse(
            reservation_id=reservation.id,
            status="committed",
            daily_limit=limits.daily_render_limit,
            used_count=usage.committed_count,
            remaining=remaining,
            committed_at=ensure_utc(reservation.committed_at) or now,
        )

    if reservation.status != "reserved":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Cannot commit reservation in status '{reservation.status}'.",
        )

    if ensure_utc(reservation.expires_at) <= now:
        reservation.status = "expired"
        usage.reserved_count = max(0, usage.reserved_count - reservation.clip_count)
        await session.commit()
        logger.warning("Cannot commit expired reservation=%s", reservation.id)
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Quota reservation has expired.",
        )

    reservation.status = "committed"
    reservation.committed_at = now
    usage.reserved_count = max(0, usage.reserved_count - reservation.clip_count)
    usage.committed_count += reservation.clip_count
    await session.commit()

    remaining = max(0, limits.daily_render_limit - usage.committed_count - usage.reserved_count)
    logger.info(
        "Committed quota reservation=%s user=%s used=%s remaining=%s",
        reservation.id,
        user_id,
        usage.committed_count,
        remaining,
    )
    return QuotaCommitResponse(
        reservation_id=reservation.id,
        status="committed",
        daily_limit=limits.daily_render_limit,
        used_count=usage.committed_count,
        remaining=remaining,
        committed_at=now,
    )


async def release_quota(
    *,
    session: AsyncSession,
    user_id: uuid.UUID,
    email: str | None,
    reservation_id: uuid.UUID,
    settings: Settings,
) -> QuotaReleaseResponse:
    """Release an un-committed reservation (e.g. render cancelled or failed)."""
    _, _, _, limits = await resolve_user_limits(session, user_id, settings, email=email)

    stmt = select(QuotaReservation).where(
        QuotaReservation.id == reservation_id,
        QuotaReservation.user_id == user_id,
    )
    reservation = (await session.execute(stmt)).scalar_one_or_none()
    if reservation is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Quota reservation not found.",
        )

    usage = await _get_or_create_usage_daily(session, user_id, reservation.usage_date)

    if reservation.status == "committed":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Cannot release an already committed reservation.",
        )

    if reservation.status == "reserved":
        reservation.status = "released"
        usage.reserved_count = max(0, usage.reserved_count - reservation.clip_count)
        await session.commit()
        logger.info(
            "Released quota reservation=%s user=%s reserved=%s",
            reservation.id,
            user_id,
            usage.reserved_count,
        )

    remaining = max(0, limits.daily_render_limit - usage.committed_count - usage.reserved_count)
    status_out = "expired" if reservation.status == "expired" else "released"
    return QuotaReleaseResponse(
        reservation_id=reservation.id,
        status=status_out,  # type: ignore[arg-type]
        daily_limit=limits.daily_render_limit,
        used_count=usage.committed_count,
        reserved_count=usage.reserved_count,
        remaining=remaining,
    )


async def get_quota_status(
    *,
    session: AsyncSession,
    user_id: uuid.UUID,
    email: str | None,
    settings: Settings,
) -> QuotaStatusResponse:
    """Return today's remaining render quota without creating a reservation."""
    now = utc_now()
    _, _, _, limits = await resolve_user_limits(session, user_id, settings, email=email)
    usage = await _get_or_create_usage_daily(session, user_id, now.date())
    await _expire_stale_reservations(session, user_id, usage, now)
    await session.commit()

    remaining = max(0, limits.daily_render_limit - usage.committed_count - usage.reserved_count)
    return QuotaStatusResponse(
        daily_limit=limits.daily_render_limit,
        used_count=usage.committed_count,
        reserved_count=usage.reserved_count,
        remaining=remaining,
    )
