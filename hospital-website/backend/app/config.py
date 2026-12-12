import os
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parents[2]
DATA_DIR = BASE_DIR / "data"
DATA_DIR.mkdir(parents=True, exist_ok=True)

DATABASE_URL = os.environ.get("DATABASE_URL", f"sqlite:///{DATA_DIR / 'hospital.db'}")
# Managed Postgres providers (Neon, Render, Supabase) hand out `postgres://` or
# `postgresql://` URLs. Point those at the psycopg 3 driver so SQLAlchemy uses
# the package we install, rather than assuming psycopg2.
if DATABASE_URL.startswith("postgres://"):
    DATABASE_URL = "postgresql+psycopg://" + DATABASE_URL[len("postgres://") :]
elif DATABASE_URL.startswith("postgresql://"):
    DATABASE_URL = "postgresql+psycopg://" + DATABASE_URL[len("postgresql://") :]

CORS_ORIGINS = os.environ.get("CORS_ORIGINS", "*").split(",")

PROGRESSION_TICK_SECONDS = 0.5
TIME_SCALE = float(os.environ.get("TIME_SCALE", "8.0"))

ON_SCENE_SECONDS = 20.0
HANDOVER_SECONDS = 12.0

DEMO_SOURCE = os.environ.get("DEMO_SOURCE", "off")

# Row prefixes written by the live demo source and national seeder. The
# national consoles use this to label synthetic data instead of presenting it
# as a real operational feed.
DEMO_TRIP_PREFIXES = tuple(
    prefix.strip()
    for prefix in os.environ.get(
        "DEMO_TRIP_PREFIXES", "demo-,trip-demo-,national-demo-"
    ).split(",")
    if prefix.strip()
)

TOKEN_TTL_HOURS = int(os.environ.get("TOKEN_TTL_HOURS", "720"))
PASSWORD_ITERATIONS = int(os.environ.get("PASSWORD_ITERATIONS", "240000"))

# How long ONE hospital has to accept before the case moves to the next
# nearest. Kept short: a crash victim cannot wait 10 minutes per hospital.
OFFER_WINDOW_MINUTES = float(os.environ.get("OFFER_WINDOW_MINUTES", "1.5"))
# How long the final all-hospitals broadcast stays open, and how long a case
# waits for capacity before it is closed as unclaimed.
BROADCAST_WINDOW_MINUTES = float(os.environ.get("BROADCAST_WINDOW_MINUTES", "10"))
BROADCAST_AFTER_STAGES = int(os.environ.get("BROADCAST_AFTER_STAGES", "3"))
ESCALATION_TICK_SECONDS = float(os.environ.get("ESCALATION_TICK_SECONDS", "5"))

INGEST_API_KEY = os.environ.get("INGEST_API_KEY", "dev-ingest-key-change-me")

NOMINATIM_URL = os.environ.get("NOMINATIM_URL", "https://nominatim.openstreetmap.org/search")
NOMINATIM_TIMEOUT = float(os.environ.get("NOMINATIM_TIMEOUT", "6"))

ROAD_ROUTER_URL = os.environ.get("ROAD_ROUTER_URL", "https://router.project-osrm.org/route/v1/driving")
ROAD_ROUTER_TIMEOUT = float(os.environ.get("ROAD_ROUTER_TIMEOUT", "5"))
ROAD_ROUTER_ENABLED = os.environ.get("ROAD_ROUTER_ENABLED", "on") == "on"
# Rank hospitals by road driving time (OSRM table) instead of straight-line
# distance. Falls back to straight-line if the router is unreachable.
ROAD_TABLE_URL = os.environ.get(
    "ROAD_TABLE_URL", ROAD_ROUTER_URL.replace("/route/", "/table/")
)
ROAD_RANKING_ENABLED = os.environ.get("ROAD_RANKING_ENABLED", "on") == "on"
# Only the N nearest (straight-line) hospitals are timed by road.
ROAD_RANKING_SHORTLIST = int(os.environ.get("ROAD_RANKING_SHORTLIST", "8"))

SEED_DEMO_LOGIN = os.environ.get("SEED_DEMO_LOGIN", "1") == "1"

# Outbound mail. Unset means the console fallback, which prints the link to
# stdout rather than sending anything.
MAIL_FROM = os.environ.get("MAIL_FROM", "")
MAIL_FROM_NAME = os.environ.get("MAIL_FROM_NAME", "Crash Response Platform")
MAIL_SMTP_HOST = os.environ.get("MAIL_SMTP_HOST", "")
MAIL_SMTP_PORT = int(os.environ.get("MAIL_SMTP_PORT", "587"))
MAIL_SMTP_USER = os.environ.get("MAIL_SMTP_USER", "")
MAIL_SMTP_PASSWORD = os.environ.get("MAIL_SMTP_PASSWORD", "")
MAIL_SMTP_STARTTLS = os.environ.get("MAIL_SMTP_STARTTLS", "1") == "1"
MAIL_SMTP_TIMEOUT = float(os.environ.get("MAIL_SMTP_TIMEOUT", "10"))

# Where the invitation link points, so the mail contains a URL the recipient
# can actually open. Without it the link is only logged.
PUBLIC_WEB_URL = os.environ.get("PUBLIC_WEB_URL", "http://localhost:5173")

INVITATION_TTL_HOURS = int(os.environ.get("INVITATION_TTL_HOURS", "72"))

# Registry claims are reviewed by a platform operator, not a hospital tenant.
# Leave unset to keep the review endpoints disabled.
REGISTRY_REVIEW_KEY = os.environ.get("REGISTRY_REVIEW_KEY", "")

# Demo mode (graduation demo): Egypt-wide hospitals with logins, demo drivers,
# past crashes, the control room and the app's crash button. Off by default;
# with it off every /demo route is 404 and nothing below is seeded.
DEMO_MODE = os.environ.get("DEMO_MODE", "off") == "on"
# The team number every demo emergency contact points at. Kept out of git.
DEMO_CONTACT_PHONE = os.environ.get("DEMO_CONTACT_PHONE", "")
DEMO_DATA_DIR = Path(__file__).resolve().parent / "demo_data"
