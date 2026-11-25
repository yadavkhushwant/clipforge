# Project: ClipForge (working name)
Monorepo: /app (Flutter), /backend (FastAPI), /docs

## Product
Mobile app that turns a YouTube video into short vertical reels (9:16) with
captions and a visible credit to the source channel. Heavy work runs ON DEVICE.
Two highlight modes: (A) algorithmic, (B) local SLM, selected via a
HighlightDetector interface.

## Hard rules
- Backend NEVER downloads or processes YouTube video. Backend only does:
  JWT verification, entitlement, quota tickets, remote config, subscription webhooks.
- Channel credit overlay is mandatory in every tier and not removable.
- User must confirm they have rights to the content before first render;
  support a Creative Commons filter.
- No secrets in the repo. Use .env files + .env.example. Never print keys.
- Every external dependency (youtube extractor, FFmpeg, SLM runtime) sits behind
  an abstract Dart interface so it can be swapped.

## Flutter conventions
- Riverpod, go_router, feature-first folders, freezed/json_serializable.
- Long work in isolates; render as a cancellable, resumable job with progress.
- flutter analyze and flutter test must pass before a task is "done".

## Backend conventions
- FastAPI, Pydantic v2, async, SQLAlchemy or supabase-py, pytest.
- Verify Supabase JWTs on every /v1 route. Version all routes under /v1.
- Dockerfile + docker-compose for local dev. ruff + pytest must pass.

## Workflow
- For each phase: write an implementation plan, wait for approval, implement,
  run tests, then summarize what I must do manually.