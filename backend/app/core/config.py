import json
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict

DEFAULT_PREFERRED_YOUTUBE_CLIENTS: list[str] = [
    "ios",
    "android_vr",
    "tv",
    "mweb",
    "android",
]

DEFAULT_HOOK_PHRASES: dict[str, float] = {
    "here is why": 0.35,
    "here's why": 0.35,
    "the secret": 0.35,
    "nobody tells you": 0.40,
    "biggest mistake": 0.40,
    "stop doing": 0.35,
    "how to": 0.25,
    "the truth about": 0.35,
    "watch what happens": 0.35,
    "wait until": 0.30,
    "most people": 0.25,
    "game changer": 0.30,
    "step by step": 0.25,
    # Hindi / Hinglish hooks
    "सबसे बड़ी गलती": 0.40,
    "असल सच": 0.35,
    "कोई नहीं बताता": 0.40,
    "सवाल यह है": 0.30,
    "सबसे बड़ा राज": 0.35,
    "sabse badi galti": 0.40,
    "koi nahi batata": 0.40,
    "asli sach": 0.35,
}

DEFAULT_TRIGGER_WORDS: dict[str, float] = {
    "secret": 0.18,
    "mistake": 0.20,
    "never": 0.14,
    "always": 0.10,
    "why": 0.14,
    "warning": 0.20,
    "shocking": 0.20,
    "proven": 0.16,
    "actually": 0.12,
    "instantly": 0.16,
    "impossible": 0.16,
    "crazy": 0.14,
    "best": 0.12,
    "worst": 0.16,
    "trick": 0.18,
    "hack": 0.18,
    "important": 0.12,
    # Hindi / Hinglish trigger words
    "सच": 0.18,
    "गलती": 0.20,
    "सावधान": 0.20,
    "क्यों": 0.14,
    "राज़": 0.18,
    "खतरनाक": 0.18,
    "sach": 0.18,
    "galti": 0.20,
    "kyon": 0.14,
}

DEFAULT_SLM_SYSTEM_PROMPT: str = (
    "You are an expert short-form video editor. Analyze the timestamped "
    "transcript chunk and return strict JSON matching the requested schema, "
    "selecting compelling standalone highlight clips."
)


@dataclass(frozen=True)
class TierLimits:
    """Resolved feature limits and metadata for a subscription tier."""

    tier: str
    daily_render_limit: int
    max_resolution: int
    slm_unlocked: bool
    name: str = ""
    description: str = ""
    features: tuple[str, ...] = ()


DEFAULT_PLANS: dict[str, TierLimits] = {
    "free": TierLimits(
        tier="free",
        name="Free",
        description="Up to 3 daily exports at 720p with Quick Scan highlight detection.",
        daily_render_limit=3,
        max_resolution=720,
        slm_unlocked=False,
        features=(
            "3 daily exports",
            "720p HD vertical reels",
            "Quick Scan highlight finder",
            "All caption styles & credit overlay",
        ),
    ),
    "pro": TierLimits(
        tier="pro",
        name="Pro",
        description="Up to 50 daily exports at 1080p Full HD with AI Deep Scan unlocked.",
        daily_render_limit=50,
        max_resolution=1080,
        slm_unlocked=True,
        features=(
            "50 daily exports",
            "1080p Full HD reels",
            "AI Deep Scan (On-device SLM) unlocked",
            "Priority updates & offline pass",
        ),
    ),
}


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

    plans_json_path: str = "app/config/plans.json"

    quota_reservation_ttl_seconds: int = 900

    slm_models_json_path: str = "app/config/slm_models.json"
    slm_model_url: str = "https://example.com/models/clipforge-slm.gguf"
    slm_model_sha256: str = "replace-with-sha256-checksum"
    slm_model_size_bytes: int = 0
    slm_min_ram_mb: int = 2048
    slm_model_version: str = "v1"
    slm_system_prompt: str = DEFAULT_SLM_SYSTEM_PROMPT
    slm_max_chars_per_chunk: int = 2400

    ingest_youtube_enabled: bool = True
    ingest_remote_notice: str = ""
    ingest_preferred_clients: list[str] = Field(
        default_factory=lambda: list(DEFAULT_PREFERRED_YOUTUBE_CLIENTS)
    )

    mode_a_min_clip_seconds: int = 20
    mode_a_max_clip_seconds: int = 45
    mode_a_max_clips: int = 5
    mode_a_window_step_seconds: int = 5
    mode_a_hook_phrases: dict[str, float] = Field(
        default_factory=lambda: dict(DEFAULT_HOOK_PHRASES)
    )
    mode_a_trigger_words: dict[str, float] = Field(
        default_factory=lambda: dict(DEFAULT_TRIGGER_WORDS)
    )
    mode_a_hook_weight: float = 0.50
    mode_a_audio_weight: float = 0.30
    mode_a_scene_weight: float = 0.20

    render_disabled_hardware_encoders: list[str] = Field(default_factory=list)
    render_prefer_gblur: bool = False
    render_bitrate_720p: str = "3500k"
    render_bitrate_1080p: str = "6000k"

    def load_plans(self) -> dict[str, TierLimits]:
        """Load active subscription plans from JSON file, with safe defaults."""
        plans = dict(DEFAULT_PLANS)
        raw_path = Path(self.plans_json_path)
        candidate = (
            raw_path
            if raw_path.is_absolute()
            else Path(__file__).resolve().parents[2] / raw_path
        )
        if candidate.exists():
            payload = json.loads(candidate.read_text(encoding="utf-8"))
            for item in payload.get("plans") or []:
                if not isinstance(item, dict) or not item.get("is_active", True):
                    continue
                tier = str(item.get("tier") or "").strip().lower()
                if not tier:
                    continue
                fallback = DEFAULT_PLANS.get(tier)
                plans[tier] = TierLimits(
                    tier=tier,
                    name=str(item.get("name") or (fallback.name if fallback else tier.title())),
                    description=str(
                        item.get("description") or (fallback.description if fallback else "")
                    ),
                    daily_render_limit=int(
                        item.get(
                            "daily_render_limit",
                            fallback.daily_render_limit if fallback else 3,
                        )
                    ),
                    max_resolution=int(
                        item.get(
                            "max_resolution",
                            fallback.max_resolution if fallback else 720,
                        )
                    ),
                    slm_unlocked=bool(
                        item.get(
                            "slm_unlocked",
                            fallback.slm_unlocked if fallback else False,
                        )
                    ),
                    features=tuple(
                        str(f)
                        for f in (
                            item.get("features") or (fallback.features if fallback else ())
                        )
                    ),
                )
        return plans

    def get_tier_limits(self, tier: str) -> TierLimits:
        """Return config-driven limits for the given tier ('free' or 'pro')."""
        plans = self.load_plans()
        normalized = tier.strip().lower()
        if normalized in plans:
            return plans[normalized]
        return plans["free"]

    def load_slm_models(self) -> tuple[dict, list[dict]]:
        """Load the multi-SLM catalog from JSON file, with safe single-model fallback."""
        raw_path = Path(self.slm_models_json_path)
        candidate = (
            raw_path
            if raw_path.is_absolute()
            else Path(__file__).resolve().parents[2] / raw_path
        )
        if candidate.exists():
            payload = json.loads(candidate.read_text(encoding="utf-8"))
            models = list(payload.get("models") or [])
            if models:
                default_id = payload.get("default_model_id")
                default_model = next(
                    (m for m in models if m.get("id") == default_id),
                    models[0],
                )
                return default_model, models

        fallback = {
            "id": self.slm_model_version or "default",
            "name": "Configured SLM",
            "description": "",
            "version": self.slm_model_version,
            "url": self.slm_model_url,
            "sha256": self.slm_model_sha256,
            "size_bytes": self.slm_model_size_bytes,
            "min_ram_mb": self.slm_min_ram_mb,
            "system_prompt": self.slm_system_prompt,
            "max_chars_per_chunk": self.slm_max_chars_per_chunk,
        }
        return fallback, [fallback]

    @property
    def effective_database_url(self) -> str:
        """Return validated async PostgreSQL URL (no SQLite fallback)."""
        raw = self.supabase_database_url.strip()
        if not raw:
            raise ValueError(
                "SUPABASE_DATABASE_URL is required and must point to PostgreSQL "
                "(SQLite fallback is disabled)."
            )
        if "your-db-password" in raw or "your-project-ref" in raw:
            raise ValueError("SUPABASE_DATABASE_URL contains unreplaced placeholder values.")
        if raw.startswith("postgres://"):
            raw = raw.replace("postgres://", "postgresql+asyncpg://", 1)
        elif raw.startswith("postgresql://"):
            raw = raw.replace("postgresql://", "postgresql+asyncpg://", 1)

        if not raw.startswith("postgresql+asyncpg://"):
            raise ValueError(
                "SUPABASE_DATABASE_URL must use a PostgreSQL scheme "
                "(postgres://, postgresql://, or postgresql+asyncpg://)."
            )
        return raw


@lru_cache
def get_settings() -> Settings:
    """Return cached application settings instance."""
    return Settings()
