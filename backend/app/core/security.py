import hmac
import uuid
from dataclasses import dataclass
from datetime import datetime, timedelta
from functools import lru_cache
from typing import Annotated

import jwt
from fastapi import Depends, Header, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from jwt import InvalidTokenError, PyJWKClient

from app.core.config import Settings, TierLimits, get_settings
from app.core.logging_config import get_logger
from app.core.time_utils import utc_now

logger = get_logger("clipforge.security")
_bearer_scheme = HTTPBearer(auto_error=False)


@dataclass(frozen=True)
class AuthenticatedUser:
    """Verified Supabase user extracted from JWT claims."""

    user_id: uuid.UUID
    email: str | None = None


@lru_cache(maxsize=4)
def _get_jwks_client(jwks_url: str) -> PyJWKClient:
    return PyJWKClient(jwks_url)


def decode_supabase_jwt(token: str, settings: Settings) -> AuthenticatedUser:
    """Verify a Supabase JWT (HS256 secret or JWKS) and return the user."""
    try:
        header = jwt.get_unverified_header(token)
        alg = header.get("alg", "HS256")
        options = {"require": ["sub", "exp"]}

        if alg.startswith("HS"):
            payload = jwt.decode(
                token,
                settings.supabase_jwt_secret,
                algorithms=["HS256", "HS384", "HS512"],
                audience=settings.supabase_jwt_audience or None,
                options=options,
            )
        else:
            jwks_url = settings.supabase_jwks_url or (
                f"{settings.supabase_url.rstrip('/')}/auth/v1/.well-known/jwks.json"
            )
            signing_key = _get_jwks_client(jwks_url).get_signing_key_from_jwt(token)
            payload = jwt.decode(
                token,
                signing_key.key,
                algorithms=[alg],
                audience=settings.supabase_jwt_audience or None,
                options=options,
            )

        user_id = uuid.UUID(str(payload["sub"]))
    except (InvalidTokenError, ValueError, KeyError, Exception) as exc:
        logger.warning("Supabase JWT verification failed: %s", type(exc).__name__)
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired authentication token.",
            headers={"WWW-Authenticate": "Bearer"},
        ) from exc

    email = payload.get("email")
    return AuthenticatedUser(user_id=user_id, email=str(email) if email else None)


async def get_current_user(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer_scheme)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> AuthenticatedUser:
    """FastAPI dependency enforcing Supabase JWT authentication on /v1 routes."""
    if credentials is None or credentials.scheme.lower() != "bearer" or not credentials.credentials:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing bearer authentication token.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return decode_supabase_jwt(credentials.credentials, settings)


def create_entitlement_token(
    *,
    user_id: uuid.UUID,
    limits: TierLimits,
    status_value: str,
    settings: Settings,
) -> tuple[str, datetime]:
    """Mint a short-lived signed entitlement token for offline verification."""
    now = utc_now()
    expires_at = now + timedelta(seconds=settings.entitlement_token_ttl_seconds)
    payload = {
        "iss": "clipforge-backend",
        "sub": str(user_id),
        "tier": limits.tier,
        "status": status_value,
        "daily_limit": limits.daily_render_limit,
        "max_resolution": limits.max_resolution,
        "slm_unlocked": limits.slm_unlocked,
        "iat": int(now.timestamp()),
        "exp": int(expires_at.timestamp()),
    }
    token = jwt.encode(payload, settings.entitlement_token_secret, algorithm="HS256")
    return token, expires_at


def verify_entitlement_token(token: str, settings: Settings) -> dict[str, object]:
    """Verify a signed entitlement token issued by ClipForge backend."""
    return jwt.decode(
        token,
        settings.entitlement_token_secret,
        algorithms=["HS256"],
        issuer="clipforge-backend",
        options={"require": ["sub", "tier", "max_resolution", "slm_unlocked", "exp"]},
    )


async def verify_revenuecat_webhook(
    settings: Annotated[Settings, Depends(get_settings)],
    authorization: Annotated[str | None, Header()] = None,
) -> None:
    """Verify the shared secret sent in RevenueCat's Authorization header."""
    expected = settings.revenuecat_webhook_auth_token
    if not expected or not authorization:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing webhook authorization.",
        )

    presented = authorization.removeprefix("Bearer ").strip()
    if not hmac.compare_digest(presented, expected):
        logger.warning("Rejected RevenueCat webhook with invalid authorization header.")
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid webhook authorization.",
        )
