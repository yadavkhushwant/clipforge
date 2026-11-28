from dataclasses import dataclass
from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


@dataclass(frozen=True)
class TierLimits:
    """Resolved feature limits for a subscription tier."""

    tier: str
    daily_render_limit: int
    max_resolution: int
    slm_unlocked: bool


class Settings(BaseSettings):
    """Application settings loaded from environment variables or .env."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_env: str = "development"
    app_port: int = 8000
    log_level: str = "info"

    supabase_url: str = "https://your-project-ref.supabase.co"
    supabase_jwt_secret: str = "dev-placeholder-secret-at-least-32-bytes"
    supabase_jwt_audience: str = "authenticated"
    supabase_jwks_url: str = ""
    supabase_database_url: str = ""

    entitlement_token_secret: str = "dev-entitlement-placeholder-secret-32b"
    entitlement_token_ttl_seconds: int = 900

    revenuecat_webhook_auth_token: str = "dev-webhook-placeholder"

    free_daily_render_limit: int = 3
    free_max_resolution: int = 720
    free_slm_unlocked: bool = False

    pro_daily_render_limit: int = 50
    pro_max_resolution: int = 1080
    pro_slm_unlocked: bool = True

    quota_reservation_ttl_seconds: int = 900

    slm_model_url: str = "https://example.com/models/clipforge-slm.gguf"
    slm_model_sha256: str = "replace-with-sha256-checksum"
    slm_model_size_bytes: int = 0
    slm_min_ram_mb: int = 4096
    slm_model_version: str = "v1"

    def get_tier_limits(self, tier: str) -> TierLimits:
        """Return config-driven limits for the given tier ('free' or 'pro')."""
        if tier == "pro":
            return TierLimits(
                tier="pro",
                daily_render_limit=self.pro_daily_render_limit,
                max_resolution=self.pro_max_resolution,
                slm_unlocked=self.pro_slm_unlocked,
            )
        return TierLimits(
            tier="free",
            daily_render_limit=self.free_daily_render_limit,
            max_resolution=self.free_max_resolution,
            slm_unlocked=self.free_slm_unlocked,
        )

    @property
    def effective_database_url(self) -> str:
        """Return normalized async Postgres URL or a local SQLite fallback for dev."""
        raw = self.supabase_database_url.strip()
        if not raw:
            return "sqlite+aiosqlite:///./clipforge_dev.db"
        if raw.startswith("postgres://"):
            return raw.replace("postgres://", "postgresql+asyncpg://", 1)
        if raw.startswith("postgresql://"):
            return raw.replace("postgresql://", "postgresql+asyncpg://", 1)
        return raw


@lru_cache
def get_settings() -> Settings:
    """Return cached application settings instance."""
    return Settings()
