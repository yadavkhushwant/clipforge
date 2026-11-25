from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import verify_revenuecat_webhook
from app.db.session import get_db_session
from app.schemas.v1 import RevenueCatWebhookPayload, WebhookAckResponse
from app.services.entitlement_service import apply_revenuecat_event

router = APIRouter(prefix="/webhooks", tags=["webhooks"])


@router.post(
    "/revenuecat",
    response_model=WebhookAckResponse,
    dependencies=[Depends(verify_revenuecat_webhook)],
)
async def handle_revenuecat_webhook(
    payload: RevenueCatWebhookPayload,
    session: Annotated[AsyncSession, Depends(get_db_session)],
) -> WebhookAckResponse:
    """Process RevenueCat subscription lifecycle webhook events."""
    user_id, result = await apply_revenuecat_event(session, payload.event)
    if result == "ignored":
        return WebhookAckResponse(status="ignored", user_id=user_id)
    return WebhookAckResponse(status="ok", user_id=user_id, tier=result)
