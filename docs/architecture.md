# ClipForge Architecture Overview

## Control-Plane vs. On-Device Boundary

| Responsibility | Backend (`/backend`) | Mobile App (`/app`) |
| --- | --- | --- |
| Video download & stream parsing | Never | Yes (`YouTubeSource` in isolate) |
| Audio/scene/SLM highlight detection | Never | Yes (`HighlightDetector` in isolate) |
| 9:16 reframe, ASS captions, credit overlay | Never | Yes (`VideoRenderer` via non-GPL FFmpeg) |
| Supabase JWT verification | Yes (`/v1/*`) | Attaches JWT to requests |
| Entitlements & short-lived signed tokens | Yes (`GET /v1/entitlement`) | Caches offline within TTL |
| Quota reserve & commit tickets | Yes (`POST /v1/quota/{reserve,commit}`) | Wraps each render job |
| Remote config & SLM model manifest | Yes (`GET /v1/config`) | Caches & enforces limits |
| Subscription webhooks | Yes (`POST /webhooks/revenuecat`) | RevenueCat SDK purchase flow |

## Swappable Abstractions (`/app/lib/core/interfaces`)

Every external dependency in `/app` sits behind an abstract Dart interface:
- `YouTubeSource` — metadata, license checks, captions, resumable stream download
- `HighlightDetector` — implemented by Mode A (algorithmic) and Mode B (local SLM)
- `SlmRuntime` — on-device SLM inference runtime
- `VideoRenderer` — 9:16 reframing, ASS captions, mandatory channel credit overlay, export
