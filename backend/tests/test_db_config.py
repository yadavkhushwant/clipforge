from unittest.mock import AsyncMock, MagicMock, patch

import pytest

from app.core.config import Settings
from app.main import create_app, lifespan


def test_effective_database_url_normalizes_postgres_schemes() -> None:
    s1 = Settings(supabase_database_url="postgres://user:pw@host:6543/postgres")
    assert s1.effective_database_url == "postgresql+asyncpg://user:pw@host:6543/postgres"

    s2 = Settings(supabase_database_url="postgresql://user:pw@host:5432/postgres")
    assert s2.effective_database_url == "postgresql+asyncpg://user:pw@host:5432/postgres"

    s3 = Settings(supabase_database_url="postgresql+asyncpg://user:pw@host:5432/postgres")
    assert s3.effective_database_url == "postgresql+asyncpg://user:pw@host:5432/postgres"


def test_effective_database_url_rejects_empty_placeholder_and_sqlite() -> None:
    with pytest.raises(ValueError, match="SUPABASE_DATABASE_URL is required"):
        _ = Settings(supabase_database_url="").effective_database_url

    with pytest.raises(ValueError, match="placeholder"):
        _ = Settings(
            supabase_database_url="postgresql://postgres:your-db-password@db.your-project-ref.supabase.co:5432/postgres"
        ).effective_database_url

    with pytest.raises(ValueError, match="PostgreSQL scheme"):
        _ = Settings(supabase_database_url="sqlite+aiosqlite:///./clipforge_dev.db").effective_database_url


async def test_lifespan_fails_startup_when_postgres_config_invalid() -> None:
    app = create_app()
    bad_settings = Settings(supabase_database_url="")
    with (
        patch("app.main.get_settings", return_value=bad_settings),
        pytest.raises(ValueError, match="SUPABASE_DATABASE_URL is required"),
    ):
        async with lifespan(app):
            pass


async def test_lifespan_fails_startup_when_postgres_unreachable(
    test_settings: Settings,
) -> None:
    app = create_app()
    with (
        patch("app.main.get_settings", return_value=test_settings),
        patch(
            "app.main.verify_database_connection",
            new=AsyncMock(side_effect=RuntimeError("connection refused")),
        ),
        pytest.raises(RuntimeError, match="connection refused"),
    ):
        async with lifespan(app):
            pass


async def test_lifespan_succeeds_when_postgres_verified(test_settings: Settings) -> None:
    app = create_app()
    fake_engine = MagicMock()
    fake_engine.dispose = AsyncMock()
    with (
        patch("app.main.get_settings", return_value=test_settings),
        patch("app.main.verify_database_connection", new=AsyncMock()),
        patch("app.main.get_engine", return_value=fake_engine),
    ):
        async with lifespan(app):
            pass
    fake_engine.dispose.assert_awaited_once()
