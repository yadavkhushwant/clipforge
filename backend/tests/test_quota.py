import uuid
from datetime import timedelta

from httpx import AsyncClient
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.core.time_utils import utc_now
from app.db.models import Entitlement, Profile, QuotaReservation, UsageDaily
from tests.conftest import auth_headers


async def test_quota_reserve_and_commit_flow_and_idempotency(
    client: AsyncClient, test_settings: Settings
) -> None:
    user_id = uuid.uuid4()
    headers = auth_headers(user_id, test_settings)

    # First reserve
    res1 = await client.post(
        "/v1/quota/reserve",
        headers=headers,
        json={"idempotency_key": "render-job-1", "clip_count": 1},
    )
    assert res1.status_code == 200
    data1 = res1.json()
    assert data1["status"] == "reserved"
    assert data1["daily_limit"] == 3
    assert data1["reserved_count"] == 1
    assert data1["used_count"] == 0
    assert data1["remaining"] == 2

    # Idempotent replay with same key
    res1_replay = await client.post(
        "/v1/quota/reserve",
        headers=headers,
        json={"idempotency_key": "render-job-1", "clip_count": 1},
    )
    assert res1_replay.status_code == 200
    assert res1_replay.json()["reservation_id"] == data1["reservation_id"]
    assert res1_replay.json()["reserved_count"] == 1

    # Commit reservation
    commit1 = await client.post(
        "/v1/quota/commit",
        headers=headers,
        json={"reservation_id": data1["reservation_id"]},
    )
    assert commit1.status_code == 200
    assert commit1.json()["status"] == "committed"
    assert commit1.json()["used_count"] == 1
    assert commit1.json()["remaining"] == 2

    # Idempotent commit replay
    commit1_replay = await client.post(
        "/v1/quota/commit",
        headers=headers,
        json={"reservation_id": data1["reservation_id"]},
    )
    assert commit1_replay.status_code == 200
    assert commit1_replay.json()["used_count"] == 1


async def test_quota_exhaustion_enforces_free_limit(
    client: AsyncClient, test_settings: Settings
) -> None:
    user_id = uuid.uuid4()
    headers = auth_headers(user_id, test_settings)

    for idx in range(3):
        reserve = await client.post(
            "/v1/quota/reserve",
            headers=headers,
            json={"idempotency_key": f"job-{idx}", "clip_count": 1},
        )
        assert reserve.status_code == 200
        commit = await client.post(
            "/v1/quota/commit",
            headers=headers,
            json={"reservation_id": reserve.json()["reservation_id"]},
        )
        assert commit.status_code == 200

    # 4th render fails with 429
    exceeded = await client.post(
        "/v1/quota/reserve",
        headers=headers,
        json={"idempotency_key": "job-4", "clip_count": 1},
    )
    assert exceeded.status_code == 429


async def test_expired_reservation_is_reclaimed_and_commit_rejected(
    client: AsyncClient,
    test_settings: Settings,
    db_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    user_id = uuid.uuid4()
    headers = auth_headers(user_id, test_settings)
    today = utc_now().date()
    expired_id = uuid.uuid4()

    async with db_session_factory() as session:
        session.add(Profile(id=user_id, email="creator@example.com"))
        session.add(Entitlement(user_id=user_id, tier="free", status="active", source="system"))
        session.add(
            UsageDaily(user_id=user_id, usage_date=today, committed_count=0, reserved_count=3)
        )
        session.add(
            QuotaReservation(
                id=expired_id,
                user_id=user_id,
                idempotency_key="stale-job",
                usage_date=today,
                clip_count=3,
                status="reserved",
                expires_at=utc_now() - timedelta(minutes=5),
            )
        )
        await session.commit()

    # Committing an expired ticket fails with 409 and reclaims reserved_count
    commit_res = await client.post(
        "/v1/quota/commit",
        headers=headers,
        json={"reservation_id": str(expired_id)},
    )
    assert commit_res.status_code == 409

    # User can now reserve again because stale reservation was reclaimed
    reserve_res = await client.post(
        "/v1/quota/reserve",
        headers=headers,
        json={"idempotency_key": "fresh-job", "clip_count": 1},
    )
    assert reserve_res.status_code == 200
    assert reserve_res.json()["remaining"] == 2


async def test_commit_other_users_reservation_returns_404(
    client: AsyncClient, test_settings: Settings
) -> None:
    user_a = uuid.uuid4()
    user_b = uuid.uuid4()

    reserve = await client.post(
        "/v1/quota/reserve",
        headers=auth_headers(user_a, test_settings),
        json={"idempotency_key": "user-a-job", "clip_count": 1},
    )
    assert reserve.status_code == 200

    res = await client.post(
        "/v1/quota/commit",
        headers=auth_headers(user_b, test_settings),
        json={"reservation_id": reserve.json()["reservation_id"]},
    )
    assert res.status_code == 404


async def test_release_quota_restores_remaining_and_is_idempotent(
    client: AsyncClient, test_settings: Settings
) -> None:
    user_id = uuid.uuid4()
    headers = auth_headers(user_id, test_settings)

    reserve = await client.post(
        "/v1/quota/reserve",
        headers=headers,
        json={"idempotency_key": "failed-render-1", "clip_count": 1},
    )
    assert reserve.status_code == 200
    assert reserve.json()["remaining"] == 2
    res_id = reserve.json()["reservation_id"]

    # Release restores remaining quota back to 3
    rel1 = await client.post(
        "/v1/quota/release",
        headers=headers,
        json={"reservation_id": res_id},
    )
    assert rel1.status_code == 200
    assert rel1.json()["status"] == "released"
    assert rel1.json()["reserved_count"] == 0
    assert rel1.json()["remaining"] == 3

    # Idempotent replay
    rel2 = await client.post(
        "/v1/quota/release",
        headers=headers,
        json={"reservation_id": res_id},
    )
    assert rel2.status_code == 200
    assert rel2.json()["remaining"] == 3

    # Cannot commit a released reservation
    commit_after = await client.post(
        "/v1/quota/commit",
        headers=headers,
        json={"reservation_id": res_id},
    )
    assert commit_after.status_code == 409


async def test_quota_status_reports_remaining_and_used(
    client: AsyncClient, test_settings: Settings
) -> None:
    user_id = uuid.uuid4()
    headers = auth_headers(user_id, test_settings)

    initial = await client.get("/v1/quota/status", headers=headers)
    assert initial.status_code == 200
    assert initial.json() == {
        "daily_limit": 3,
        "used_count": 0,
        "reserved_count": 0,
        "remaining": 3,
    }

    res = await client.post(
        "/v1/quota/reserve",
        headers=headers,
        json={"idempotency_key": "status-job-1", "clip_count": 1},
    )
    assert res.status_code == 200
    commit = await client.post(
        "/v1/quota/commit",
        headers=headers,
        json={"reservation_id": res.json()["reservation_id"]},
    )
    assert commit.status_code == 200

    after = await client.get("/v1/quota/status", headers=headers)
    assert after.status_code == 200
    assert after.json()["used_count"] == 1
    assert after.json()["remaining"] == 2
