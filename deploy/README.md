# Deploying the platform

| Part | Port | Notes |
|---|---|---|
| AI model (`ai-model/serve`) | 7001 | `POST /predict`. Needs `models/random_forest_v1_final.joblib`, else demo mode |
| Hospital backend | 8000 | `POST /cases`, `GET /cases/{id}/status` (X-Ingest-Key) |
| Analytics | 8001 | Reads the backend's SQLite file **read-only** |
| Website | 80 | Hospital consoles + authority dashboard |

## One free server (recommended for the project)
Analytics reads the backend's database **file**, so backend + analytics must
run on the same machine. Put everything on one VM (e.g. Oracle Cloud Always
Free, or Google Cloud's always-free e2-micro if the model fits in RAM):

```bash
git clone https://github.com/Ahmed-Essam-Ahmed/crash-response-platform.git
cd crash-response-platform/deploy
cp .env.example .env && nano .env        # PUBLIC_HOST, INGEST_API_KEY
mkdir -p models && cp /path/random_forest_v1_final.joblib models/
docker compose up -d --build
```
Open ports 80, 7001, 8000, 8001 in the VM firewall.

Build the app against it:
```
flutter build apk --dart-define=AI_API_URL=http://<PUBLIC_HOST>:7001 ^
  --dart-define=HOSPITAL_API_URL=http://<PUBLIC_HOST>:8000 ^
  --dart-define=HOSPITAL_INGEST_KEY=<INGEST_API_KEY>
```
Plain `http://` works in **debug** builds only. For a release APK put the
server behind HTTPS (e.g. Caddy with a free domain) and use `https://` URLs.

**Memory:** the model needs about 600 MB of RAM once loaded, so the server
needs at least 1 GB in total (2 GB is comfortable with the other services).
Render's free plan (512 MB) is too small for it.

## AI model alone on Cloud Run
```bash
cd ai-model/serve && cp ../models/random_forest_v1_final.joblib .
# add  COPY random_forest_v1_final.joblib /models/  to the Dockerfile, then:
gcloud run deploy safedrive-ai --source . --memory 2Gi --allow-unauthenticated
```

## Free managed services: Neon + Render + Vercel

Everything online with no server to administer and no credit card:

| Piece | Provider | Free tier |
|---|---|---|
| Database | [Neon](https://neon.tech) Postgres | 1 GB storage, scales to zero |
| Backend + analytics | [Render](https://render.com) web services | 750 instance-hours/workspace/mo, sleeps after 15 min idle |
| Website | [Vercel](https://vercel.com) | static hosting |

The analytics service now reads Postgres when `DATABASE_URL` is set (it still
falls back to the SQLite file locally), so the two Render services no longer
need a shared disk.

### 1. Database — Neon

Create a project, open **Connect**, and copy the **Direct connection** string
(not the `-pooler` one; the direct session supports the read-only `SET` and
prepared statements both services use). It looks like
`postgresql://user:pass@ep-xxx.region.aws.neon.tech/neondb?sslmode=require`.

### 2. Backend + analytics — Render Blueprint

The repo ships [`render.yaml`](../render.yaml) with both services. In Render:
**New + → Blueprint → connect this repo → Apply**. Paste the Neon URL as
`DATABASE_URL` for **both** services. Leave `DEMO_SOURCE=on` for a lively demo.
`PUBLIC_WEB_URL` is the Vercel URL from step 3 (set it after and redeploy).

You get `https://<name>.onrender.com` URLs, e.g.
`https://crash-backend.onrender.com` and `https://crash-analytics.onrender.com`.

### 3. Website — Vercel

Import the repo, set **Root Directory** to `hospital-website/web` (framework
auto-detects Vite; `vercel.json` handles SPA routing). Add build-time env vars:

```
VITE_API=https://crash-backend.onrender.com
VITE_WS=wss://crash-backend.onrender.com
VITE_ANALYTICS_API=https://crash-analytics.onrender.com
```

Deploy, then copy the Vercel URL back into the backend's `PUBLIC_WEB_URL` and
redeploy the backend.

### 4. Sign in

`authority@egypt.gov` / `authority123` opens the national dashboard.
Hospital console demo accounts are seeded by `SEED_DEMO_LOGIN` (e.g.
`riverside@demo.hospital` / `hospital123`).

Free-tier notes: a sleeping Render service takes ~1 min to wake, and keeping
both services awake 24/7 exceeds the 750 free instance-hours. The Render free
filesystem is ephemeral — that is why state lives in Neon, not a SQLite file.

The AI model (`ai-model/serve`) needs ~600 MB RAM and does not fit Render's
512 MB free plan; host it on Hugging Face Spaces or keep the AI step local.
