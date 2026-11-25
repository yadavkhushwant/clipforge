from fastapi import FastAPI

from app.api.v1.router import v1_router
from app.api.v1.routes_webhooks import router as webhooks_router
from app.core.config import get_settings


def create_app() -> FastAPI:
    """Create and configure the FastAPI application instance."""
    settings = get_settings()
    app = FastAPI(
        title="ClipForge Control Plane API",
        version="0.1.0",
        docs_url="/docs" if settings.app_env != "production" else None,
        redoc_url=None,
    )

    @app.get("/health", tags=["health"])
    async def health_check() -> dict[str, str]:
        return {
            "status": "ok",
            "service": "clipforge-backend",
            "env": settings.app_env,
        }

    app.include_router(v1_router)
    app.include_router(webhooks_router)

    return app


app = create_app()
