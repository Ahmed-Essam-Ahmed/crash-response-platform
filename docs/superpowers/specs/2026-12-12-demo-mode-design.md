# SafeDrive demo mode + redesign — design

Date: 2026-12-12 · Owner: Ahmed Khaled · Branch: `feature/demo-mode` (from `integration/safedrive-full`)

## 1. Intent

The graduation examiners must be able to watch the whole SafeDrive chain work live, on realistic
data, with one tap: crash → AI decision → countdown → alerts → hospital offer → hospital accepts →
analytics. Today a demo needs hand-set GPS, one test driver, three hospitals, an empty analytics
dashboard, no view of what the AI decided, and you only see a case if you happen to be signed in
to the hospital that got it. The product also looks generic ("cheap AI-made"); it should look
like a real emergency-services product.

## 2. Goals

1. **Crash button (app):** one tap → a random driver from the website database, a random point on
   a real road anywhere in Egypt, randomised crash sensor data that the real AI model confirms as
   a crash, then the normal app flow (countdown, I'M OK, alerts, hospital report).
2. **Control room (website, demo-only):** every hospital with its live count of active cases; the
   count goes up and flashes when a case lands; one click opens that hospital's console signed in.
   A bar there brings you back to the control room.
3. **AI log page:** a minimal page on the AI server that lists every decision live: time, source,
   input summary, the 11 features, crash score, threshold, verdict.
4. **Seed data (website database):**
   - 50 fictional but believable Egyptian drivers (name, age, sex, blood type, conditions,
     medications, allergies, 1–3 emergency contacts with believable names/relations).
   - 100 past crashes across Egypt over the last ~6 months, fully closed with offers, acceptance,
     ETAs and event timelines, so the analytics dashboard has history.
   - Egypt's real hospitals (from OpenStreetMap), each with a demo login.
5. **Redesign** in direction **A · Emergency bold** across the app, the website and the AI page.

## 3. Decisions already made (with the user)

- Control room is a **demo-only** account; it does not exist when demo mode is off.
- Every demo alert reaches **the team only**: all seeded contacts carry the team's registered phone
  number; Telegram goes to @safedrive_hazem_bot's started chats. No stranger can be texted.
- The crash button is **demo-only** (hidden unless the app is built in demo mode).
- Locations can be anywhere in Egypt (not limited to Cairo) — made possible because every seeded
  hospital gets a login.
- Visual direction A: signal red `#E5322D`, ink `#141414`, white, safety green `#19B37A`;
  Archivo (800/900) for titles, Inter for text; 10 px corners; shield-with-pulse logo.
- No online hosting for now: AI on Ahmed Khaled's laptop, website on Ahmed Essam's laptop, same
  Wi-Fi.

## 4. Non-goals

- Driver accounts / driver login. Drivers are records, not users.
- Online hosting (files for Hugging Face stay parked in `hf-space/`).
- Changing detection thresholds, the AI model, or triage rules.
- Arabic UI.

## 5. Anti-goals (would be a failure even if it "works")

- The demo crash **skipping** the real detector or the real AI call.
- Any SMS/call reaching a number outside the team.
- Demo features (control room, impersonation, `/demo/*` endpoints, crash button) reachable when
  demo mode is off.
- Breaking existing behaviour or tests (app 82, backend 209, analytics, AI server tests must pass).
- A redesign that hurts readability of the hospital console under pressure.

## 6. Approaches considered

| Choice | Options | Picked | Why |
|---|---|---|---|
| Where drivers/hospitals/past crashes live | (a) website DB, (b) bundled in app | **(a)** | Analytics and hospitals see the same data; app stays thin. |
| How the crash runs | (a) app sends generated data through its real engine + AI, (b) server fabricates the case | **(a)** | Examiners see the real path; (b) proves nothing. |
| Hospital list source | (a) OpenStreetMap, fetched once on the laptop, committed as JSON, (b) hand-typed list, (c) live fetch at demo time | **(a)** | Real names/places at scale; no internet needed at demo; cloud workspace cannot reach OSM. |
| Road points | (a) points sampled from OSM trunk/primary/secondary roads in the same fetch, (b) random coords snapped by OSRM | **(a)** + optional OSRM snap | Always on a real road even offline. |
| Control-room sign-in | (a) server mints a session for the target hospital, (b) store every hospital password in the browser | **(a)** | One click, no passwords handled in the page. |
| AI log | (a) inside the AI server, (b) separate service | **(a)** | Nothing extra to run. |

## 7. Design

### 7.1 Demo mode switch

- Backend env `DEMO_MODE=on` (default off). Gates: seeding, `/demo/*` endpoints, the control-room
  account, impersonation. With it off, those routes return 404 and the account is not created.
- The existing synthetic-case generator (`DEMO_SOURCE`) and its 27 fake "Emergency Hospital" hubs
  are **not used** in demo mode; hubs already in a database are deactivated (excluded from offers)
  when demo mode seeds the real registry. *(builder's call how: `is_active` flag or delete.)*
- App: `--dart-define=DEMO_MODE=true` shows the crash button; run scripts pass it.

### 7.2 Data generation (one-off, offline, committed)

A script run on Ahmed Khaled's laptop (it has internet) queries OpenStreetMap Overpass for Egypt:

- `amenity=hospital` nodes/ways with a name → name (English, fallback Arabic `name:ar`), lat/lon,
  governorate (from `addr:governorate`/admin boundary or nearest governorate centroid), `emergency`
  tag, operator type.
- Road points: sample ~600 points along `highway=trunk|primary|secondary` ways, spread by
  governorate, each with the road's name if any.

Output committed to `hospital-website/backend/app/data/egypt_hospitals.json` and
`.../egypt_road_points.json`. A second script (deterministic seed) generates
`.../demo_drivers.json` (50 drivers) — names from common Egyptian first/family names, plausible
age/sex/blood-type distribution, 0–2 chronic conditions with matching medications.

**Trauma level heuristic:** university / general / "main" / teaching hospitals → 3; central /
district → 2; others → 1. Beds 20–400 and ambulances 2–10 scaled by level. Hospitals without a
name or coordinates are dropped; obvious non-emergency facilities (psychiatric, dental, fertility,
eye-only, veterinary) are dropped.

### 7.3 Seeding (backend, idempotent, on startup when `DEMO_MODE=on`)

- Registry + tenant hospitals from `egypt_hospitals.json` (stable `code` = slug of name +
  governorate; skip existing). Existing Riverside / City General / Northside stay as they are.
- Each hospital gets a staff login `<code>@demo.hospital` / `hospital123` and its ambulances.
- Drivers: new table `demo_drivers` (+ contacts JSON). Every contact's phone = env
  `DEMO_CONTACT_PHONE` (the team number); names/relations stay believable.
- 100 past crashes: deterministic generator, timestamps over the last 180 days, locations from road
  points weighted by governorate population, severities 2–10 with realistic mix, nearest eligible
  hospital as acceptor, full event timeline (detected → offered → accepted → en route → at scene →
  transporting → arrived → closed), some declined offers and a few cancelled/false alarms. Marked
  with `trip_id` prefix `seed-` so re-runs never duplicate. Ambulances are left free afterwards.
- Analytics then reads them as normal (it already reads `incidents`, `incident_events`,
  `case_offers`, `patient_profiles`).

### 7.4 Backend endpoints (demo mode only)

- `GET /demo/scenario` (ingest key) → `{driver, contacts, location:{lat,lon,label,governorate}}`:
  random driver + random road point (optionally snapped with the existing OSRM nearest call;
  falls back to the raw point).
- Control room:
  - account `control@demo.safedrive` / `control123`, role `demo_control`, created only in demo mode.
  - `GET /demo/control/hospitals` → every active hospital with `active_cases`, `pending_offers`,
    governorate, trauma level; changes pushed over the existing live stream (or polled every 3 s —
    builder's call).
  - `POST /demo/control/open/{hospital_code}` → a normal hospital session token for that
    hospital's demo staff user. Only callable by `demo_control`.

### 7.5 Website

- New **Control room** screen for `demo_control`: search box, governorate filter, list sorted by
  active cases then name, live counts, row flash on increase, a map of hospitals with active cases.
  "Open" stores the control token in sessionStorage, switches to the hospital token, and shows a
  top bar "Viewing as <hospital> · Back to control room".
- No change to hospital console behaviour other than the redesign.

### 7.6 App

- **Crash button** on the home screen (demo build only): "Simulate crash".
  1. `GET /demo/scenario` → driver, contacts, road point.
  2. Generate a sensor window from the severe-impact / rollover / side-impact patterns with random
     seed and bounded variation (peak g, Δv, yaw, speed before 40–120 km/h), all within physical
     limits.
  3. Pre-check with the AI (`POST /predict`). If the verdict is not a crash, regenerate (max 5
     tries; the last falls back to the strongest pattern). This guarantees the demo ends in a crash
     while the AI still makes the real decision.
  4. Run that window through the real detection engine (as Test mode does). For this run only, the
     location provider returns the road point and the medical profile / contacts are the driver's.
  5. Normal countdown → I'M OK cancels; otherwise dispatch: SMS + call to the driver's contacts
     (= team number), Telegram to the bot chats, case to the hospital with the driver's profile.
- Emergency screen shows which driver and where ("Mariam Adel, 34 · Cairo–Alex Desert Rd").

### 7.7 AI log page

- AI server keeps the last 500 decisions in memory and appends each to `predictions.jsonl`.
- Requests may send `X-Source: app|demo|test` (default `app`).
- `GET /` → page (direction A) listing decisions newest first, auto-refresh every 2 s: time,
  source, rows in / resampled, speed before, the 11 features, crash score vs threshold bar, verdict,
  latency. Click a row for the full input summary. `GET /logs?limit=` returns JSON.

### 7.8 Redesign (direction A)

- Shared tokens: red `#E5322D`, ink `#141414`, white, green `#19B37A`, greys; Archivo + Inter;
  10 px radius; shield-with-pulse logo (SVG, plus app launcher icon and website favicon).
- App: new Flutter theme (fonts bundled as assets, no runtime download), redesigned home,
  emergency, countdown, test mode, settings, medical profile, contacts screens; consistent icon
  set; launcher icon + splash.
- Website: auth screen, hospital console, authority dashboard, control room, platform admin —
  tokens, typography, logo, icons. Layout logic unchanged.
- AI page: same tokens.

## 8. Constraints

- Website code is Ahmed Essam's, app UI Hazem's, AI server Omar's: all work goes on
  `feature/demo-mode`, pushed; nothing to `main`. Ahmed Essam pulls and restarts.
- No secrets in git (`secrets.json`, tokens, the team number stays in env / secrets).
- Must run fully on the LAN with no internet at demo time (except Telegram/SMS delivery and the
  optional OSRM snap).
- Existing test suites stay green; new behaviour gets tests.

## 9. Open items only the user can answer

- **The team's registered phone number** for `DEMO_CONTACT_PHONE` (kept out of git).
- Team members open @safedrive_hazem_bot and press Start (needed for Telegram).

## 10. Left to the builder

Exact table/columns for drivers, push vs poll for control-room counts, how hubs are deactivated,
generator distributions within the ranges above, component structure of the redesign.
