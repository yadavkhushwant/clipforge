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
