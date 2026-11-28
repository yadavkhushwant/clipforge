from app.core.config import Settings


def test_effective_database_url_normalizes_postgres_schemes() -> None:
    s1 = Settings(supabase_database_url="postgres://user:pw@host:6543/postgres")
    assert s1.effective_database_url == "postgresql+asyncpg://user:pw@host:6543/postgres"

    s2 = Settings(supabase_database_url="postgresql://user:pw@host:5432/postgres")
    assert s2.effective_database_url == "postgresql+asyncpg://user:pw@host:5432/postgres"

    s3 = Settings(supabase_database_url="")
    assert s3.effective_database_url.startswith("sqlite+aiosqlite:")
