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

## Moving the database to Postgres (later)
The backend already reads `DATABASE_URL`, but analytics only reads SQLite
files. Moving to Postgres (e.g. Neon) means porting `data-analytics/service/store.py`
and `auth.py` from `sqlite3` to SQLAlchemy first.
