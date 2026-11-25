# Deploying ClipForge Backend to Render (Free Tier)

The repository includes a root [render.yaml](file:///d:/khushwant-projects/viral-clip/render.yaml) Blueprint and a Cloud-ready [Dockerfile](file:///d:/khushwant-projects/viral-clip/backend/Dockerfile) that binds `0.0.0.0:${PORT:-8000}` automatically.

---

## Step 1: Push the Repository to GitHub (or GitLab)

Render deploys from a Git repository. Verify `.gitignore` keeps `.env` files excluded before committing:

```powershell
cd d:\khushwant-projects\viral-clip
git init
git add .
git status   # Confirm backend/.env and app/.env are NOT listed
git commit -m "Initial ClipForge monorepo"
git branch -M main
git remote add origin https://github.com/<your-username>/<your-repo>.git
git push -u origin main
```

---

## Step 2: Create the Service on Render

### Option A — Blueprint (Fastest, uses `render.yaml`)
1. Sign up / log in at [Render](https://dashboard.render.com/) (free tier requires no credit card for Web Services).
2. Click **New + → Blueprint**.
3. Connect your GitHub repository and select `render.yaml`.
4. Render will prompt you for the `sync: false` secrets — paste these values from your local `backend/.env`:
   - `SUPABASE_URL`
   - `SUPABASE_JWT_SECRET`
   - `SUPABASE_DATABASE_URL` *(use Supabase's **IPv4 Pooler** URI with `postgresql+asyncpg://...`, see below)*
   - `ENTITLEMENT_TOKEN_SECRET`
   - `REVENUECAT_WEBHOOK_AUTH_TOKEN`
5. Click **Apply** to build and deploy.

### Option B — Manual Web Service
1. Click **New + → Web Service** and select your repository.
2. Configure:
   - **Language / Runtime:** `Docker`
   - **Root Directory:** `backend`
   - **Instance Type:** `Free`
   - **Health Check Path:** `/health`
3. Under **Environment Variables**, add the variables from [backend/.env.example](file:///d:/khushwant-projects/viral-clip/backend/.env.example) with `APP_ENV=production`.
4. Click **Create Web Service**.

---

## Step 3: Supabase IPv4 Pooler Connection String

Render's free network connects over IPv4 by default, while Supabase's direct `db.<ref>.supabase.co:5432` host is IPv6-only unless IPv4 add-on is enabled.

1. In Supabase Dashboard → **Connect** → **Transaction pooler** (port `6543`) or **Session pooler** (port `5432`).
2. Copy the URI and replace `postgresql://` with `postgresql+asyncpg://`:
   ```text
   postgresql+asyncpg://postgres.<project-ref>:<YOUR_DB_PASSWORD>@aws-0-<region>.pooler.supabase.com:6543/postgres
   ```
   ([session.py](file:///d:/khushwant-projects/viral-clip/backend/app/db/session.py) already disables `asyncpg` statement caching for PgBouncer compatibility.)

---

## Step 4: Verify & Update App + RevenueCat

1. Wait for Render deploy logs to show `Your service is live` at `https://<your-service>.onrender.com`.
2. Test `/health`:
   ```powershell
   Invoke-RestMethod "https://<your-service>.onrender.com/health"
   ```
   Expected: `{"status":"ok","service":"clipforge-backend","env":"production"}` *(note: Render free tier spins down after 15 minutes of inactivity, so the first request after idle takes ~30–50 seconds to wake up).*
3. Update `app/.env`:
   ```env
   API_BASE_URL=https://<your-service>.onrender.com
   ```
4. In **RevenueCat → Integrations → Webhooks**, set:
   - **URL:** `https://<your-service>.onrender.com/webhooks/revenuecat`
   - **Authorization header:** `Bearer <your-REVENUECAT_WEBHOOK_AUTH_TOKEN>`
