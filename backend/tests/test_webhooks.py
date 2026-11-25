import uuid
from datetime import timedelta

from httpx import AsyncClient

from app.core.config import Settings
from app.core.time_utils import utc_now
from tests.conftest import auth_headers


async def test_webhook_rejects_missing_or_invalid_auth(
    client: AsyncClient, test_settings: Settings
) -> None:
    payload = {
        "event": {
            "id": "evt-1",
            "type": "INITIAL_PURCHASE",
            "app_user_id": str(uuid.uuid4()),
        }
    }

    missing = await client.post("/webhooks/revenuecat", json=payload)
    assert missing.status_code == 401

    invalid = await client.post(
        "/webhooks/revenuecat",
        headers={"Authorization": "Bearer wrong-token"},
        json=payload,
    )
    assert invalid.status_code == 401


async def test_webhook_purchase_and_expiration_updates_entitlement(
    client: AsyncClient, test_settings: Settings
) -> None:
    user_id = uuid.uuid4()
    webhook_headers = {"Authorization": f"Bearer {test_settings.revenuecat_webhook_auth_token}"}
    future_ms = int((utc_now() + timedelta(days=30)).timestamp() * 1000)

    purchase_res = await client.post(
        "/webhooks/revenuecat",
        headers=webhook_headers,
        json={
            "event": {
                "id": "evt-purchase",
                "type": "INITIAL_PURCHASE",
                "app_user_id": str(user_id),
                "product_id": "clipforge_pro_monthly",
                "expiration_at_ms": future_ms,
            }
        },
    )
    assert purchase_res.status_code == 200
    assert purchase_res.json() == {"status": "ok", "user_id": str(user_id), "tier": "pro"}

    # Entitlement endpoint now reflects Pro limits
    entitlement_res = await client.get(
        "/v1/entitlement", headers=auth_headers(user_id, test_settings)
    )
    assert entitlement_res.status_code == 200
    ent_body = entitlement_res.json()
    assert ent_body["tier"] == "pro"
    assert ent_body["limits"]["daily_render_limit"] == 25
    assert ent_body["limits"]["max_resolution"] == 1080
    assert ent_body["limits"]["slm_unlocked"] is True

    # Expiration downgrades user back to free
    expire_res = await client.post(
        "/webhooks/revenuecat",
        headers=webhook_headers,
        json={
            "event": {
                "id": "evt-expire",
                "type": "EXPIRATION",
                "app_user_id": str(user_id),
                "expiration_at_ms": int((utc_now() - timedelta(minutes=1)).timestamp() * 1000),
            }
        },
    )
    assert expire_res.status_code == 200
    assert expire_res.json()["tier"] == "free"

    entitlement_after = await client.get(
        "/v1/entitlement", headers=auth_headers(user_id, test_settings)
    )
    assert entitlement_after.status_code == 200
    assert entitlement_after.json()["tier"] == "free"
    assert entitlement_after.json()["limits"]["slm_unlocked"] is False


async def test_webhook_ignores_non_uuid_or_unknown_event(
    client: AsyncClient, test_settings: Settings
) -> None:
    webhook_headers = {"Authorization": test_settings.revenuecat_webhook_auth_token}

    non_uuid = await client.post(
        "/webhooks/revenuecat",
        headers=webhook_headers,
        json={
            "event": {
                "id": "evt-anon",
                "type": "INITIAL_PURCHASE",
                "app_user_id": "$RCAnonymousID:abc",
            }
        },
    )
    assert non_uuid.status_code == 200
    assert non_uuid.json()["status"] == "ignored"
