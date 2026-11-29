# Deploying ClipForge Backend to Google Cloud Run

The `/backend` FastAPI service is already configured for Cloud Run:
- [Dockerfile](file:///d:/khushwant-projects/viral-clip/backend/Dockerfile) listens on `${PORT:-8000}` (Cloud Run injects `PORT=8080`).
- [backend/.dockerignore](file:///d:/khushwant-projects/viral-clip/backend/.dockerignore) prevents `.env`, `.venv`, and local SQLite DB files from entering the container image.
- [session.py](file:///d:/khushwant-projects/viral-clip/backend/app/db/session.py) disables `asyncpg` prepared-statement caching (`statement_cache_size=0`) so Supabase's IPv4 connection pooler works on Cloud Run.

---

## Step 1: Install Google Cloud CLI (`gcloud`) & Enable APIs

1. Install the [Google Cloud CLI](https://cloud.google.com/sdk/docs/install) (not currently installed on this machine) and reopen PowerShell.
2. Authenticate and select your Google Cloud project (ensure billing is enabled on the project):
   ```powershell
   gcloud auth login
   gcloud config set project YOUR_GCP_PROJECT_ID
   ```
3. Enable the required APIs:
   ```powershell
   gcloud services enable `
     run.googleapis.com `
     cloudbuild.googleapis.com `
     artifactregistry.googleapis.com `
     secretmanager.googleapis.com
   ```
   *(If `gcloud run deploy --source .` later reports that the default Compute service account does not exist during Cloud Build, also enable `compute.googleapis.com` once—it incurs `$0` unless you create VM instances.)*

---

## Step 2: Use Supabase's IPv4 Pooler & Apply Migrations

> [!IMPORTANT]
> Supabase's direct database host (`db.<ref>.supabase.co:5432`) is IPv6-only unless you purchase Supabase's IPv4 add-on. For Cloud Run, use Supabase's **Connection Pooler** URL (IPv4-compatible). Also ensure [001_init.sql](file:///d:/khushwant-projects/viral-clip/backend/migrations/001_init.sql) has been applied—the backend strictly requires PostgreSQL and refuses to start if `entitlements` or `usage_daily` is missing.

1. In Supabase Dashboard → **Connect** (top bar) → **Transaction pooler** (port `6543`) or **Session pooler** (port `5432`).
2. Copy the URI and switch the prefix to `postgresql+asyncpg://`:
   ```text
   postgresql+asyncpg://postgres.<project-ref>:<YOUR_DB_PASSWORD>@aws-0-<region>.pooler.supabase.com:6543/postgres
   ```

---

## Step 3: Store Secrets in Secret Manager & Create Runtime Service Account

Never pass secrets as plain `--set-env-vars` in production. Store them in Secret Manager:

```powershell
# Create each secret
$secrets = @(
  "clipforge-supabase-jwt-secret",
  "clipforge-supabase-db-url",
  "clipforge-entitlement-secret",
  "clipforge-rc-webhook-token"
)
foreach ($s in $secrets) {
  gcloud secrets create $s --replication-policy="automatic"
}
```

Add the secret values cleanly without trailing newlines or leftover files:

```powershell
# Example for each secret (replace placeholder with your real value):
[System.IO.File]::WriteAllText("$env:TEMP\sec.txt", "YOUR_SUPABASE_JWT_SECRET")
gcloud secrets versions add clipforge-supabase-jwt-secret --data-file="$env:TEMP\sec.txt"
Remove-Item "$env:TEMP\sec.txt"
```

Repeat for:
- `clipforge-supabase-db-url` → `postgresql+asyncpg://...`
- `clipforge-entitlement-secret` → random 64-hex secret
- `clipforge-rc-webhook-token` → random 64-hex secret

Create a dedicated least-privilege runtime service account for Cloud Run (fresh GCP projects may not have `<projectNumber>-compute@developer.gserviceaccount.com` yet) and grant it `roles/secretmanager.secretAccessor`:

```powershell
$projectId = "YOUR_GCP_PROJECT_ID"

gcloud iam service-accounts create clipforge-runner `
  --project=$projectId `
  --display-name="ClipForge Cloud Run Runtime"

$sa = "clipforge-runner@$projectId.iam.gserviceaccount.com"

foreach ($s in @("clipforge-supabase-jwt-secret", "clipforge-supabase-db-url", "clipforge-entitlement-secret", "clipforge-rc-webhook-token")) {
  gcloud secrets add-iam-policy-binding $s `
    --project=$projectId `
    --member="serviceAccount:$sa" `
    --role="roles/secretmanager.secretAccessor"
}
```

---

## Step 4: Deploy to Cloud Run from `/backend`

Ensure [plans.json](file:///d:/khushwant-projects/viral-clip/backend/app/config/plans.json) and [slm_models.json](file:///d:/khushwant-projects/viral-clip/backend/app/config/slm_models.json) contain your intended production settings (they are bundled into `/app/app` by [Dockerfile](file:///d:/khushwant-projects/viral-clip/backend/Dockerfile)), then run from `d:\khushwant-projects\viral-clip\backend`:

```powershell
cd d:\khushwant-projects\viral-clip\backend

gcloud run deploy clipforge-backend `
  --source . `
  --region us-central1 `
  --service-account "clipforge-runner@YOUR_GCP_PROJECT_ID.iam.gserviceaccount.com" `
  --allow-unauthenticated `
  --min-instances 0 `
  --max-instances 5 `
  --memory 512Mi `
  --cpu 1 `
  --set-env-vars "APP_ENV=production,SUPABASE_URL=https://YOUR_REF.supabase.co,SUPABASE_JWT_AUDIENCE=authenticated,PLANS_JSON_PATH=app/config/plans.json,SLM_MODELS_JSON_PATH=app/config/slm_models.json" `
  --set-secrets "SUPABASE_JWT_SECRET=clipforge-supabase-jwt-secret:latest,SUPABASE_DATABASE_URL=clipforge-supabase-db-url:latest,ENTITLEMENT_TOKEN_SECRET=clipforge-entitlement-secret:latest,REVENUECAT_WEBHOOK_AUTH_TOKEN=clipforge-rc-webhook-token:latest"
```

---

## Step 5: Verify & Wire Mobile + RevenueCat

1. Cloud Run will print your service URL, e.g.:
   `https://clipforge-backend-xxxxxx-uc.a.run.app`
2. Test the health endpoint:
   ```powershell
   Invoke-RestMethod "https://clipforge-backend-xxxxxx-uc.a.run.app/health"
   ```
   Expected: `{"status":"ok","service":"clipforge-backend","env":"production"}`.
3. Update `app/.env` and build/run Flutter with `--dart-define-from-file=.env` (since `.env` is not bundled as a Flutter asset):
   ```env
   API_BASE_URL=https://clipforge-backend-xxxxxx-uc.a.run.app
   ```
   ```powershell
   cd d:\khushwant-projects\viral-clip\app
   flutter run --dart-define-from-file=.env
   ```
4. In **RevenueCat Dashboard → Integrations → Webhooks**, set:
   - **URL:** `https://clipforge-backend-xxxxxx-uc.a.run.app/webhooks/revenuecat`
   - **Authorization header:** `Bearer <your-REVENUECAT_WEBHOOK_AUTH_TOKEN>`

---

## Step 6: Updating Cloud Run When Backend Code or Config Changes

### 1. Code, [plans.json](file:///d:/khushwant-projects/viral-clip/backend/app/config/plans.json), or [slm_models.json](file:///d:/khushwant-projects/viral-clip/backend/app/config/slm_models.json) changed

Test locally first, then redeploy from `d:\khushwant-projects\viral-clip\backend`:

```powershell
cd d:\khushwant-projects\viral-clip\backend

# 1. Run linter & tests before deploying
.\.venv\Scripts\python.exe -m ruff check app tests
.\.venv\Scripts\python.exe -m pytest

# 2. Rebuild and deploy a new revision (keeps existing env vars, secrets, and service account)
gcloud run deploy clipforge-backend `
  --source . `
  --region us-central1
```

- Cloud Run automatically preserves your `--service-account`, `--set-secrets`, and existing env vars when those flags are omitted, shifts traffic to the new revision only if startup succeeds, and keeps the same `.run.app` URL.
- If a bad deploy breaks startup (for example, failed Postgres startup check), the previous healthy revision stays live and receives traffic.

### 2. Only environment variables changed (no code change)

Use `--update-env-vars` (never `--set-env-vars`, which overwrites all other env vars):

```powershell
gcloud run services update clipforge-backend `
  --region us-central1 `
  --update-env-vars "INGEST_YOUTUBE_ENABLED=true"
```

### 3. Only a secret changed (e.g. rotated DB password or webhook token)

Add a new version to Secret Manager, destroy the old version (to stay under the 6 active versions Always Free limit), and trigger a new revision so running containers pick up `:latest`:

```powershell
[System.IO.File]::WriteAllText("$env:TEMP\sec.txt", "NEW_SECRET_VALUE")
gcloud secrets versions add clipforge-rc-webhook-token --data-file="$env:TEMP\sec.txt"
Remove-Item "$env:TEMP\sec.txt"

# Destroy old version (e.g. version 1) to keep costs at $0
gcloud secrets versions destroy 1 --secret=clipforge-rc-webhook-token

# Roll a new Cloud Run revision to load `:latest` without rebuilding code
gcloud run services update clipforge-backend `
  --region us-central1 `
  --update-env-vars "SECRET_REFRESH_TS=$(Get-Date -Format o)"
```

### 4. Keep Artifact Registry under the 0.5 GB free tier

Each `--source .` deploy adds a container image to Artifact Registry (`cloud-run-source-deploy`). Delete old unused images periodically:

```powershell
gcloud artifacts docker images list us-central1-docker.pkg.dev/YOUR_GCP_PROJECT_ID/cloud-run-source-deploy/clipforge-backend
```
