import uuid
from datetime import UTC, datetime

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings, TierLimits
from app.core.logging_config import get_logger
from app.core.time_utils import ensure_utc, utc_now
from app.db.models import Entitlement, Profile
from app.schemas.v1 import RevenueCatEvent

logger = get_logger("clipforge.entitlement")


async def ensure_profile(
    session: AsyncSession,
    user_id: uuid.UUID,
    email: str | None = None,
) -> Profile:
    """Fetch or create a user profile row."""
    profile = await session.get(Profile, user_id)
    if profile is None:
        profile = Profile(id=user_id, email=email)
        session.add(profile)
        await session.flush()
    elif email and profile.email != email:
        profile.email = email
        await session.flush()
    return profile


async def get_or_create_entitlement(
    session: AsyncSession,
    user_id: uuid.UUID,
    email: str | None = None,
) -> Entitlement:
    """Fetch or initialize a user's entitlement (defaults to free tier)."""
    await ensure_profile(session, user_id, email=email)
    entitlement = await session.get(Entitlement, user_id)
    if entitlement is None:
        entitlement = Entitlement(user_id=user_id, tier="free", status="active", source="system")
        session.add(entitlement)
        await session.flush()
    return entitlement


def resolve_effective_tier(
    entitlement: Entitlement,
    now: datetime | None = None,
) -> tuple[str, str]:
    """Return effective ('free'|'pro', status) accounting for expiration."""
    current = now or utc_now()
    expires_at = ensure_utc(entitlement.expires_at)

    if entitlement.tier == "pro":
        if expires_at is not None and expires_at <= current:
            return "free", "expired"
        if entitlement.status in {"active", "grace", "canceled"}:
            return "pro", entitlement.status
    return "free", entitlement.status if entitlement.tier == "free" else "expired"


async def resolve_user_limits(
    session: AsyncSession,
    user_id: uuid.UUID,
    settings: Settings,
    email: str | None = None,
) -> tuple[Entitlement, str, str, TierLimits]:
    """Ensure entitlement exists and return (entitlement, effective_tier, status, TierLimits)."""
    entitlement = await get_or_create_entitlement(session, user_id, email=email)
    effective_tier, effective_status = resolve_effective_tier(entitlement)
    limits = settings.get_tier_limits(effective_tier)
    return entitlement, effective_tier, effective_status, limits


async def apply_revenuecat_event(
    session: AsyncSession,
    event: RevenueCatEvent,
) -> tuple[uuid.UUID | None, str]:
    """Apply a RevenueCat webhook event to the user's entitlement record."""
    try:
        user_id = uuid.UUID(event.app_user_id)
    except ValueError:
        return None, "ignored"

    entitlement = await get_or_create_entitlement(session, user_id)
    now = utc_now()
    expires_at = (
        datetime.fromtimestamp(event.expiration_at_ms / 1000, tz=UTC)
        if event.expiration_at_ms is not None
        else None
    )

    event_type = event.type.upper()
    if event_type in {"INITIAL_PURCHASE", "RENEWAL", "UNCANCELLATION", "PRODUCT_CHANGE"}:
        entitlement.tier = "pro"
        entitlement.status = "active"
        entitlement.expires_at = expires_at
    elif event_type == "BILLING_ISSUE":
        entitlement.tier = "pro"
        entitlement.status = "grace"
        if expires_at is not None:
            entitlement.expires_at = expires_at
    elif event_type == "CANCELLATION":
        if expires_at is not None and expires_at > now:
            entitlement.tier = "pro"
            entitlement.status = "canceled"
            entitlement.expires_at = expires_at
        else:
            entitlement.tier = "free"
            entitlement.status = "expired"
            entitlement.expires_at = expires_at
    elif event_type == "EXPIRATION":
        entitlement.tier = "free"
        entitlement.status = "expired"
        entitlement.expires_at = expires_at
    else:
        return user_id, "ignored"

    entitlement.source = "revenuecat"
    if event.product_id:
        entitlement.product_id = event.product_id
    entitlement.updated_at = now
    await session.commit()
    logger.info(
        "Applied RevenueCat event=%s user=%s tier=%s status=%s",
        event_type,
        user_id,
        entitlement.tier,
        entitlement.status,
    )
    return user_id, entitlement.tier
