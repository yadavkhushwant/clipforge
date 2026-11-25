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

---

## Step 2: Use Supabase's IPv4 Pooler Connection String

> [!IMPORTANT]
> Supabase's direct database host (`db.<ref>.supabase.co:5432`) is IPv6-only unless you purchase Supabase's IPv4 add-on. For Cloud Run, use Supabase's **Connection Pooler** URL (IPv4-compatible):

1. In Supabase Dashboard → **Connect** (top bar) → **Transaction pooler** (port `6543`) or **Session pooler** (port `5432`).
2. Copy the URI and switch the prefix to `postgresql+asyncpg://`:
   ```text
   postgresql+asyncpg://postgres.<project-ref>:<YOUR_DB_PASSWORD>@aws-0-<region>.pooler.supabase.com:6543/postgres
   ```

---

## Step 3: Store Secrets in Google Secret Manager

Never pass secrets as plain `--set-env-vars` in production. Store them in Secret Manager:

```powershell
# Create each secret (paste the secret value without trailing newline)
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

Add the secret values (using `cmd /c` or a temporary stdin pipe without saving to disk):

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

Grant the Cloud Run runtime service account access to read those secrets (replace `PROJECT_NUMBER` with `gcloud projects describe YOUR_GCP_PROJECT_ID --format="value(projectNumber)"`):

```powershell
$projectNumber = gcloud projects describe YOUR_GCP_PROJECT_ID --format="value(projectNumber)"
$sa = "$projectNumber-compute@developer.gserviceaccount.com"

foreach ($s in @("clipforge-supabase-jwt-secret", "clipforge-supabase-db-url", "clipforge-entitlement-secret", "clipforge-rc-webhook-token")) {
  gcloud secrets add-iam-policy-binding $s `
    --member="serviceAccount:$sa" `
    --role="roles/secretmanager.secretAccessor"
}
```

---

## Step 4: Deploy to Cloud Run from `/backend`

Run from `d:\khushwant-projects\viral-clip\backend`:

```powershell
cd d:\khushwant-projects\viral-clip\backend

gcloud run deploy clipforge-backend `
  --source . `
  --region us-central1 `
  --allow-unauthenticated `
  --min-instances 0 `
  --max-instances 5 `
  --memory 512Mi `
  --cpu 1 `
  --set-env-vars "APP_ENV=production,SUPABASE_URL=https://YOUR_REF.supabase.co,SUPABASE_JWT_AUDIENCE=authenticated,FREE_DAILY_RENDER_LIMIT=3,FREE_MAX_RESOLUTION=720,FREE_SLM_UNLOCKED=false,PRO_DAILY_RENDER_LIMIT=50,PRO_MAX_RESOLUTION=1080,PRO_SLM_UNLOCKED=true,SLM_MODEL_URL=https://your-cdn/model.gguf,SLM_MODEL_SHA256=your-sha256,SLM_MODEL_SIZE_BYTES=0,SLM_MIN_RAM_MB=4096,SLM_MODEL_VERSION=v1" `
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
3. Update `app/.env`:
   ```env
   API_BASE_URL=https://clipforge-backend-xxxxxx-uc.a.run.app
   ```
4. In **RevenueCat Dashboard → Integrations → Webhooks**, set:
   - **URL:** `https://clipforge-backend-xxxxxx-uc.a.run.app/webhooks/revenuecat`
   - **Authorization header:** `Bearer <your-REVENUECAT_WEBHOOK_AUTH_TOKEN>`
