# ClipForge — Complete Account & Environment Setup Guide

This guide walks you step by step through creating every external account, generating keys, configuring mobile stores, and running ClipForge end to end.

> [!IMPORTANT]
> Never commit real `.env` files, API secrets, or keystore files to Git. Always keep real keys in `backend/.env` and `app/.env` (both are gitignored).

---

## Recommended Setup Order

1. **Create local `.env` files** from `.env.example`
2. **Google Cloud Console** (for Google Sign-In)
3. **Supabase** (Database + Email & Google Auth + JWTs)
4. **Backend API** (run locally or deploy to get a public HTTPS URL)
5. **Google Play Console & Apple App Store Connect** (subscription products)
6. **RevenueCat** (entitlements, offerings, and webhook to your backend)
7. **GGUF Model Hosting** (optional for Mode B local SLM)
8. **Flutter Mobile Permissions & End-to-End Smoke Test**

---

## Step 1: Create Local `.env` Files

From the repository root (`viral-clip/`):

```bash
cp backend/.env.example backend/.env
cp app/.env.example app/.env
```

On Windows PowerShell:

```powershell
Copy-Item backend/.env.example backend/.env
Copy-Item app/.env.example app/.env
```

Generate two random 32-byte secrets for your backend (run twice and paste into `backend/.env`):

```bash
python -c "import secrets; print(secrets.token_hex(32))"
```

- Paste the first into `ENTITLEMENT_TOKEN_SECRET=...`
- Paste the second into `REVENUECAT_WEBHOOK_AUTH_TOKEN=...`

---

## Step 2: Google Cloud Console (Google Sign-In)

1. Go to [Google Cloud Console](https://console.cloud.google.com/) and create a new project (e.g., `ClipForge`).
2. Navigate to **APIs & Services → OAuth consent screen**:
   - Choose **External** (or Internal for Workspace testing) and fill in App Name (`ClipForge`), Support Email, and Developer Contact.
   - Add scopes: `email`, `profile`, `openid`.
   - Under **Test users**, add your own Gmail address while in testing mode.
3. Navigate to **APIs & Services → Credentials → Create Credentials → OAuth client ID** and create **three** clients:
   - **Client A — Web application** (required by Supabase AND Android `serverClientId`):
     - Under **Authorized redirect URIs**, temporarily leave blank — you will add Supabase's callback URL in Step 3 (`https://<your-project-ref>.supabase.co/auth/v1/callback`).
     - Save the **Client ID** (`GOOGLE_WEB_CLIENT_ID` in `app/.env`) and **Client Secret** (for Supabase).
   - **Client B — Android**:
     - Package name: `com.clipforge.clipforge` (matches `applicationId` in `app/android/app/build.gradle.kts`)
     - SHA-1 certificate fingerprint (get your debug SHA-1 on Windows/macOS/Linux):
       ```bash
       cd app/android
       ./gradlew signingReport
       ```
       (Copy the `SHA1` under `Variant: debug`, `Config: debug`.)
   - **Client C — iOS**:
     - Bundle ID: `com.clipforge.app`
     - Save the **iOS Client ID** (`GOOGLE_IOS_CLIENT_ID` in `app/.env`) and its **iOS URL scheme** (looks like `com.googleusercontent.apps.<numeric-prefix>`).

---

## Step 3: Supabase (Auth & Postgres Database)

1. Go to [Supabase](https://supabase.com/), sign up/sign in, and click **New Project** (e.g., `clipforge`). Save your **Database Password**.
2. **Run the Database Migration:**
   - Open **SQL Editor** in the left sidebar.
   - Open `backend/migrations/001_init.sql`, paste its full SQL into the editor, and click **Run**.
   - Confirm tables exist under **Table Editor**: `profiles`, `entitlements`, `usage_daily`, `quota_reservations`.
3. **Collect Supabase Keys:**
   - Go to **Project Settings → API** (or **Data API** / **API Keys**):
     - Copy **Project URL** → set `SUPABASE_URL` in both `backend/.env` and `app/.env`.
     - Copy **anon / publishable key** → set `SUPABASE_ANON_KEY` in `app/.env`.
   - Go to **Project Settings → JWT Keys** (or **API → JWT Settings**):
     - Copy **JWT Secret** → set `SUPABASE_JWT_SECRET` in `backend/.env`. *(If your project uses asymmetric RS256/ES256 signing keys instead, set `SUPABASE_JWKS_URL=https://<your-project-ref>.supabase.co/auth/v1/.well-known/jwks.json`.)*
   - Go to **Project Settings → Database → Connection string (URI)**:
     - Copy the URI and change the scheme from `postgresql://` to `postgresql+asyncpg://`:
       ```text
       SUPABASE_DATABASE_URL=postgresql+asyncpg://postgres:<YOUR_DB_PASSWORD>@db.<your-project-ref>.supabase.co:5432/postgres
       ```
4. **Enable Email & Google Auth:**
   - Go to **Authentication → Providers**:
     - Ensure **Email** is enabled.
     - Enable **Google**, paste the **Web Client ID** and **Web Client Secret** from Step 2, and copy the displayed **Callback URL** (`https://<your-project-ref>.supabase.co/auth/v1/callback`).
   - Return to Google Cloud Console → **Credentials → Web Client** → add that Callback URL to **Authorized redirect URIs**.

---

## Step 4: Run & Deploy the FastAPI Backend (`/backend`)

### Option A — Run Locally (for Emulator / Local Dev)

```bash
cd backend
uv venv
uv pip install -e ".[dev]"
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Or with Docker:

```bash
cd backend
docker compose up --build
```

Verify `http://localhost:8000/health` returns `{"status": "ok", ...}`.

- **Android Emulator** connects to your host machine via `API_BASE_URL=http://10.0.2.2:8000` (already the default in `app/.env.example`).
- **iOS Simulator** connects via `API_BASE_URL=http://127.0.0.1:8000`.

### Option B — Deploy Backend (Required for RevenueCat Webhooks & Physical Devices)

Deploy `/backend` (using `backend/Dockerfile`) to any container host (Railway, Render, Fly.io, Cloud Run, etc.) with all variables from `backend/.env` configured as environment secrets, and set `APP_ENV=production`.

Once deployed, set `API_BASE_URL=https://<your-api-domain>` in `app/.env`.

---

## Step 5: Google Play Console & Apple App Store Connect

> You only need these when ready to test real/sandbox In-App Purchases (Phase 7). You can test Mode A, ingest, rendering, and free-tier quota before setting up store accounts.

### Google Play (Android)
1. Register a [Google Play Console](https://play.google.com/console) developer account (\$25 one-time fee).
2. Create an app with package name `com.clipforge.app` and upload an initial internal-testing `.aab` build (`flutter build appbundle`) so Billing APIs activate.
3. Under **Monetize → Products → Subscriptions**, create subscription products (e.g., `clipforge_pro_monthly` with a base plan).
4. Follow RevenueCat's Play Service Credentials guide to create a Google Cloud Service Account JSON key with Play Billing permissions for RevenueCat.

### Apple App Store Connect (iOS)
1. Enroll in the [Apple Developer Program](https://developer.apple.com/) (\$99/year).
2. Register Bundle ID `com.clipforge.app` in Apple Developer portal with **In-App Purchase** capability enabled.
3. In [App Store Connect](https://appstoreconnect.apple.com/), create your app and under **Subscriptions** create a subscription group (`ClipForge Pro`) and product (e.g., `clipforge_pro_monthly`).
4. Generate an **In-App Purchase Key** (`.p8`) and **App-Specific Shared Secret** to upload to RevenueCat, and create Sandbox Tester Apple IDs under **Users and Access → Sandbox**.

---

## Step 6: RevenueCat (Subscriptions & Webhook Sync)

1. Create an account at [RevenueCat](https://www.revenuecat.com/) and create a new Project (`ClipForge`).
2. Add two Apps inside the project:
   - **Google Play Store** app (`com.clipforge.app`) + upload your Play Service Account JSON.
   - **Apple App Store** app (`com.clipforge.app`) + upload your App Store Connect credentials.
3. **Create the Entitlement:**
   - Go to **Product Catalog → Entitlements → + New**.
   - Identifier **must** be exact: `pro` (matches `proEntitlementId = 'pro'` in `app/lib/features/paywall/subscription_repository.dart`).
4. **Add Products & Offering:**
   - Import/create your Android & iOS store products under **Products** and attach them to the `pro` entitlement.
   - Create an **Offering** with identifier `default` (marked as **Current**) and add packages (e.g., `$rc_monthly`) linked to your Pro products.
5. **Copy Public SDK Keys to `app/.env`:**
   - Go to **Project Settings → API Keys**:
     - Copy the Google Play **Public API Key** → `REVENUECAT_ANDROID_API_KEY` in `app/.env`.
     - Copy the Apple App Store **Public API Key** → `REVENUECAT_IOS_API_KEY` in `app/.env`.
6. **Configure the Webhook to Your Backend:**
   - Go to **Integrations → Webhooks → + New**:
     - **Webhook URL:** `https://<your-api-domain>/webhooks/revenuecat`
     - **Authorization header value:** `Bearer <your-REVENUECAT_WEBHOOK_AUTH_TOKEN>` (must match `REVENUECAT_WEBHOOK_AUTH_TOKEN` in `backend/.env`).
     - Save and click **Send Test Event** to verify `200 OK` on `/webhooks/revenuecat`.

---

## Step 7: Host the GGUF Model for Mode B (Optional / Pro)

Mode A (algorithmic highlight detection) works out of the box with zero model download. To enable **Mode B (Local GGUF SLM)** for Pro users:

1. Pick a compact instruction-tuned GGUF model (recommended ~1B–3B Q4_K_M, e.g., `Qwen2.5-1.5B-Instruct-Q4_K_M.gguf`).
2. Compute its exact SHA-256 checksum and byte size:
   - macOS/Linux:
     ```bash
     sha256sum model.gguf
     wc -c < model.gguf
     ```
   - Windows PowerShell:
     ```powershell
     Get-FileHash .\model.gguf -Algorithm SHA256
     (Get-Item .\model.gguf).Length
     ```
3. Upload `model.gguf` to an HTTPS file host or CDN that supports HTTP `Range` requests (e.g., Cloudflare R2 public bucket, AWS S3 + CloudFront, or Hugging Face direct resolve URL).
4. Set these fields in `backend/.env`:
   ```env
   SLM_MODEL_URL=https://your-cdn.example.com/qwen2.5-1.5b-instruct-q4_k_m.gguf
   SLM_MODEL_SHA256=<64-char-lowercase-sha256>
   SLM_MODEL_SIZE_BYTES=<exact-byte-count>
   SLM_MIN_RAM_MB=4096
   SLM_MODEL_VERSION=qwen2.5-1.5b-q4km-v1
   ```
5. Ensure native `llama.cpp` shared libraries required by `llama_cpp_dart` (`libllama.so` on Android / Metal framework on iOS) are packaged in your release build. If absent or device RAM is below `SLM_MIN_RAM_MB`, ClipForge automatically falls back to Mode A.

---

## Step 8: Mobile Platform Manifests & Running the App

### Android (`app/android/app/src/main/AndroidManifest.xml` & `build.gradle.kts`)
- Verify `minSdk` is at least `24` (required by `ffmpeg_kit_flutter_new_video`).
- Ensure `<uses-permission android:name="android.permission.INTERNET"/>` is present for release builds.
- For saving reels to the device gallery (`gal`), add:
  ```xml
  <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29"/>
  <uses-permission android:name="android.permission.READ_MEDIA_VIDEO"/>
  ```

### iOS (`app/ios/Runner/Info.plist`)
- Add Photos permissions for saving rendered reels:
  ```xml
  <key>NSPhotoLibraryAddUsageDescription</key>
  <string>ClipForge saves your rendered 9:16 reels to your Photo Library.</string>
  <key>NSPhotoLibraryUsageDescription</key>
  <string>ClipForge needs Photo Library access to save reels into the ClipForge album.</string>
  ```
- Add your Google Sign-In reversed iOS Client ID URL scheme:
  ```xml
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>com.googleusercontent.apps.YOUR_IOS_CLIENT_ID_PREFIX</string>
      </array>
    </dict>
  </array>
  ```

### Bundle `.env` (or Pass `--dart-define`) & Run

If running locally with `app/.env`, either pass keys with `--dart-define-from-file=.env`:

```bash
cd app
flutter pub get
dart run build_runner build --force-jit
flutter run --dart-define-from-file=.env
```

*(Using `--dart-define-from-file=.env` avoids adding `.env` to `pubspec.yaml` assets, keeping CI and Git clean.)*

---

## Step 9: End-to-End Verification Checklist

1. **Auth & Onboarding:** Sign in with Email or Google → confirm the **Creator Rights & Attribution** checkbox → land on Home.
2. **Ingest:** Toggle **Creative Commons only** → search or paste a YouTube URL → verify channel credit, caption cue count, and resumable download (pause + resume).
3. **Highlights (Mode A):** Tap **Find Highlights (Mode A)** → verify ranked clips appear.
4. **Trim & Render (Free Tier):** Select a clip → nudge start/end → render → confirm output is `720p`, 9:16 blurred fill, word-highlighted captions, and visible non-removable channel credit → test **Save to Gallery** & **Share**.
5. **Quota & Paywall:** Exhaust 3 free renders → confirm the 4th attempt shows the `429` quota prompt with **Upgrade to Pro** → complete a Sandbox purchase in the Paywall → verify RevenueCat webhook upgrades your Supabase `entitlements` row to `pro` → re-render at `1080p` and test **Mode B (GGUF SLM)** in Settings & Highlights.
