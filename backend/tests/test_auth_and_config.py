import uuid

from httpx import AsyncClient

from app.core.config import Settings
from app.core.security import verify_entitlement_token
from tests.conftest import auth_headers


async def test_v1_routes_require_valid_jwt(client: AsyncClient, test_settings: Settings) -> None:
    user_id = uuid.uuid4()

    # Missing token
    res_missing = await client.get("/v1/config")
    assert res_missing.status_code == 401

    # Invalid signature
    bad_headers = auth_headers(
        user_id,
        test_settings,
        secret_override="wrong-secret-at-least-32-bytes-long",
    )
    res_bad_sig = await client.get("/v1/entitlement", headers=bad_headers)
    assert res_bad_sig.status_code == 401

    # Expired token
    expired_headers = auth_headers(user_id, test_settings, expires_delta_seconds=-60)
    res_expired = await client.get("/v1/config", headers=expired_headers)
    assert res_expired.status_code == 401

    # Wrong audience
    wrong_aud_headers = auth_headers(user_id, test_settings, audience="anon")
    res_wrong_aud = await client.get("/v1/config", headers=wrong_aud_headers)
    assert res_wrong_aud.status_code == 401


async def test_get_config_returns_configured_tiers(
    client: AsyncClient, test_settings: Settings
) -> None:
    user_id = uuid.uuid4()
    res = await client.get("/v1/config", headers=auth_headers(user_id, test_settings))
    assert res.status_code == 200

    body = res.json()
    assert body["tiers"]["free"] == {
        "tier": "free",
        "daily_render_limit": 3,
        "max_resolution": 720,
        "slm_unlocked": False,
        "name": "Free",
        "description": "Free test plan",
        "features": ["3 daily exports", "720p HD vertical reels"],
    }
    assert body["tiers"]["pro"] == {
        "tier": "pro",
        "daily_render_limit": 25,
        "max_resolution": 1080,
        "slm_unlocked": True,
        "name": "Pro",
        "description": "Pro test plan",
        "features": ["25 daily exports", "1080p Full HD reels"],
    }
    assert body["slm_model"]["id"] == "qwen2.5-0.5b-q4"
    assert len(body["slm_models"]) == 3
    assert {m["id"] for m in body["slm_models"]} == {
        "qwen2.5-0.5b-q4",
        "llama-3.2-1b-q4",
        "qwen2.5-1.5b-q4",
    }
    assert "system_prompt" in body["slm_model"]
    assert body["slm_model"]["max_chars_per_chunk"] == 2400

    assert body["ingest"]["youtube_enabled"] is True
    assert body["ingest"]["remote_notice"] is None
    assert "ios" in body["ingest"]["preferred_clients"]

    assert body["mode_a"]["min_clip_seconds"] == 20
    assert body["mode_a"]["max_clip_seconds"] == 45
    assert body["mode_a"]["max_clips"] == 5
    assert "here is why" in body["mode_a"]["hook_phrases"]
    assert "सबसे बड़ी गलती" in body["mode_a"]["hook_phrases"]
    assert body["mode_a"]["hook_weight"] == 0.50

    assert body["render"]["disabled_hardware_encoders"] == []
    assert body["render"]["prefer_gblur"] is False
    assert body["render"]["bitrate_720p"] == "3500k"
    assert body["render"]["bitrate_1080p"] == "6000k"


async def test_get_entitlement_returns_signed_short_lived_token(
    client: AsyncClient, test_settings: Settings
) -> None:
    user_id = uuid.uuid4()
    res = await client.get("/v1/entitlement", headers=auth_headers(user_id, test_settings))
    assert res.status_code == 200

    body = res.json()
    assert body["user_id"] == str(user_id)
    assert body["tier"] == "free"
    assert body["limits"]["daily_render_limit"] == 3
    assert body["limits"]["max_resolution"] == 720
    assert body["limits"]["slm_unlocked"] is False

    decoded = verify_entitlement_token(body["entitlement_token"], test_settings)
    assert decoded["sub"] == str(user_id)
    assert decoded["tier"] == "free"
    assert decoded["max_resolution"] == 720
    assert decoded["slm_unlocked"] is False
    assert decoded["daily_limit"] == 3


def test_default_plans_json_loads_and_falls_back() -> None:
    default_settings = Settings()
    plans = default_settings.load_plans()
    assert "free" in plans and "pro" in plans
    assert plans["free"].daily_render_limit > 0
    assert plans["pro"].daily_render_limit >= plans["free"].daily_render_limit
    assert plans["pro"].max_resolution >= plans["free"].max_resolution
    assert plans["pro"].slm_unlocked is True
    assert len(plans["pro"].features) > 0

    missing_settings = Settings(plans_json_path="/nonexistent/plans.json")
    assert missing_settings.get_tier_limits("free").daily_render_limit == 3
    assert missing_settings.get_tier_limits("pro").daily_render_limit == 50
    assert missing_settings.get_tier_limits("unknown").tier == "free"
