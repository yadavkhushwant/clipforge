# ClipForge

Mobile app (Flutter, Android & iOS) that turns a YouTube video into short 9:16 vertical reels with burned-in captions and a mandatory, non-removable credit to the source channel. All video ingestion, highlight detection, and rendering run **on device**.

## Monorepo Layout

- `/app` — Flutter mobile app (Riverpod, `go_router`, `freezed`, feature-first architecture)
- `/backend` — Thin FastAPI control plane (Supabase JWT auth, entitlements, quota tickets, remote config, RevenueCat webhooks)
- `/docs` — Architecture and operational documentation

## Prerequisites

- Flutter SDK (`>=3.38`, Dart `>=3.10`)
- Python `3.12+` and `uv` (or `pip`)
- Docker & Docker Compose (optional, for containerized backend dev)

## Environment Setup

1. Copy environment templates (never commit real `.env` files):
   ```bash
   cp backend/.env.example backend/.env
   cp app/.env.example app/.env
   ```
2. Fill in your Supabase, RevenueCat, and signing secrets in the `.env` files.

## Running Locally

### Backend (`/backend`)

```bash
cd backend
uv venv
uv pip install -e ".[dev]"
uvicorn app.main:app --reload --port 8000
```

Or with Docker:

```bash
cd backend
docker compose up --build
```

Verify: `GET http://localhost:8000/health`

### Flutter App (`/app`)

```bash
cd app
flutter pub get
dart run build_runner build --force-jit
flutter run
```

## Lint & Tests

Using `Makefile` (from repo root):

```bash
make check
```

Or individually:

- Backend: `ruff check app tests` and `pytest`
- Flutter: `flutter analyze` and `flutter test`
