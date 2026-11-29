import json
import uuid
from collections.abc import AsyncIterator
from datetime import timedelta
from pathlib import Path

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
def test_settings(tmp_path: Path) -> Settings:
    plans_file = tmp_path / "plans.json"
    plans_file.write_text(
        json.dumps(
            {
                "plans": [
                    {
                        "tier": "free",
                        "name": "Free",
                        "description": "Free test plan",
                        "daily_render_limit": 3,
                        "max_resolution": 720,
                        "slm_unlocked": False,
                        "features": ["3 daily exports", "720p HD vertical reels"],
                        "is_active": True,
                    },
                    {
                        "tier": "pro",
                        "name": "Pro",
                        "description": "Pro test plan",
                        "daily_render_limit": 25,
                        "max_resolution": 1080,
                        "slm_unlocked": True,
                        "features": ["25 daily exports", "1080p Full HD reels"],
                        "is_active": True,
                    },
                ]
            }
        ),
        encoding="utf-8",
    )
    return Settings(
        app_env="test",
        supabase_jwt_secret="test-supabase-jwt-secret-minimum-32-bytes",
        supabase_jwt_audience="authenticated",
        supabase_database_url="postgresql+asyncpg://test:test@localhost:5432/clipforge_test",
        entitlement_token_secret="test-entitlement-signing-secret-32-bytes",
        entitlement_token_ttl_seconds=600,
        revenuecat_webhook_auth_token="test-rc-webhook-secret",
        plans_json_path=str(plans_file),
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
