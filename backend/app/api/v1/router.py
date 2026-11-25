from fastapi import APIRouter, Depends

from app.api.v1.routes_config import router as config_router
from app.api.v1.routes_entitlement import router as entitlement_router
from app.api.v1.routes_quota import router as quota_router
from app.core.security import get_current_user

v1_router = APIRouter(
    prefix="/v1",
    dependencies=[Depends(get_current_user)],
)
v1_router.include_router(config_router)
v1_router.include_router(entitlement_router)
v1_router.include_router(quota_router)
