from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

from app.api.v1.router import v1_router
from app.api.v1.routes_webhooks import router as webhooks_router
from app.core.config import get_settings
from app.core.logging_config import configure_logging, get_logger
from app.db.session import get_engine, verify_database_connection

logger = get_logger("clipforge.api")


@asynccontextmanager
async def lifespan(_app: FastAPI) -> AsyncIterator[None]:
    """Fail startup if PostgreSQL config, connectivity, or required schema fails."""
    settings = get_settings()
    try:
        _ = settings.effective_database_url
        await verify_database_connection()
        logger.info("PostgreSQL database connection verified.")
    except Exception:
        logger.exception("PostgreSQL startup check failed; aborting application startup.")
        raise

    try:
        yield
    finally:
        try:
            await get_engine().dispose()
        except Exception:
            logger.debug("Engine dispose skipped during failed/partial shutdown.")


def create_app() -> FastAPI:
    """Create and configure the FastAPI application instance."""
    settings = get_settings()
    configure_logging(settings.log_level)
    app = FastAPI(
        title="ClipForge Control Plane API",
        version="0.1.0",
        docs_url="/docs" if settings.app_env != "production" else None,
        redoc_url=None,
        lifespan=lifespan,
    )

    @app.exception_handler(Exception)
    async def unhandled_exception_handler(request: Request, exc: Exception) -> JSONResponse:
        logger.exception("Unhandled error on %s %s", request.method, request.url.path)
        return JSONResponse(status_code=500, content={"detail": "Internal server error."})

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
