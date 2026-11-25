import uuid
from collections.abc import AsyncIterator
from datetime import timedelta

import jwt
import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

from app.core.config import Settings, get_settings
from app.core.time_utils import utc_now
from app.db.models import Base
from app.db.session import get_db_session
from app.main import create_app


@pytest.fixture
def test_settings() -> Settings:
    return Settings(
        app_env="test",
        supabase_jwt_secret="test-supabase-jwt-secret-minimum-32-bytes",
        supabase_jwt_audience="authenticated",
        entitlement_token_secret="test-entitlement-signing-secret-32-bytes",
        entitlement_token_ttl_seconds=600,
        revenuecat_webhook_auth_token="test-rc-webhook-secret",
        free_daily_render_limit=3,
        free_max_resolution=720,
        free_slm_unlocked=False,
        pro_daily_render_limit=25,
        pro_max_resolution=1080,
        pro_slm_unlocked=True,
        quota_reservation_ttl_seconds=300,
    )


@pytest.fixture
async def db_session_factory() -> AsyncIterator[async_sessionmaker[AsyncSession]]:
    engine = create_async_engine("sqlite+aiosqlite:///:memory:")
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)

    factory = async_sessionmaker(engine, expire_on_commit=False)
    try:
        yield factory
    finally:
        await engine.dispose()


@pytest.fixture
async def client(
    test_settings: Settings,
    db_session_factory: async_sessionmaker[AsyncSession],
) -> AsyncIterator[AsyncClient]:
    app = create_app()

    async def override_get_db_session() -> AsyncIterator[AsyncSession]:
        async with db_session_factory() as session:
            yield session

    app.dependency_overrides[get_settings] = lambda: test_settings
    app.dependency_overrides[get_db_session] = override_get_db_session

    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as async_client:
        yield async_client


def make_supabase_jwt(
    *,
    user_id: uuid.UUID,
    settings: Settings,
    email: str = "creator@example.com",
    audience: str = "authenticated",
    expires_delta_seconds: int = 3600,
    secret_override: str | None = None,
) -> str:
    now = utc_now()
    payload = {
        "sub": str(user_id),
        "email": email,
        "aud": audience,
        "iat": int(now.timestamp()),
        "exp": int((now + timedelta(seconds=expires_delta_seconds)).timestamp()),
    }
    return jwt.encode(
        payload,
        secret_override or settings.supabase_jwt_secret,
        algorithm="HS256",
    )


def auth_headers(
    user_id: uuid.UUID,
    settings: Settings,
    **kwargs: object,
) -> dict[str, str]:
    token = make_supabase_jwt(user_id=user_id, settings=settings, **kwargs)  # type: ignore[arg-type]
    return {"Authorization": f"Bearer {token}"}
