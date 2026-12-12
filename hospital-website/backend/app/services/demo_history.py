"""100 past crashes so the analytics dashboard has history (demo mode only).

Deterministic (seeded), idempotent (trip ids start with "seed-"), and every
case is finished: ambulances are never left attached to history.
"""

import json
import random
from datetime import datetime, timedelta

from .. import models
from ..config import DEMO_DATA_DIR
from ..domain import triage
from ..domain.geo import haversine_m
from ..domain.lifecycle import HAPPY_PATH, Status

PREFIX = "seed-"

# Rough population share (millions), so Cairo/Giza/Alexandria dominate.
POPULATION = {
    "Cairo": 10.3, "Giza": 9.4, "Alexandria": 5.5, "Qalyubia": 6.0, "Sharqia": 7.8, "Dakahlia": 7.0,
    "Gharbia": 5.4, "Monufia": 4.6, "Beheira": 6.9, "Kafr El Sheikh": 3.6, "Damietta": 1.6,
    "Port Said": 0.8, "Ismailia": 1.4, "Suez": 0.8, "Fayoum": 4.0, "Beni Suef": 3.5, "Minya": 6.0,
    "Asyut": 4.9, "Sohag": 5.6, "Qena": 3.5, "Luxor": 1.4, "Aswan": 1.6, "Red Sea": 0.4,
    "New Valley": 0.3, "Matrouh": 0.5, "North Sinai": 0.5, "South Sinai": 0.1,
}
MECHANISMS = ["frontal", "frontal", "rear", "side", "side", "rollover"]
# Commute-heavy hours.
HOURS = [7, 8, 8, 9, 13, 14, 15, 16, 17, 17, 18, 19, 20, 21, 22, 23, 1, 3]
# Minutes spent in each step after acceptance (en route, on scene, transport, handover).
STEP_MINUTES = {
    Status.CONTACTS_NOTIFIED: (0.2, 0.6),
    Status.AMBULANCE_ASSIGNED: (0.5, 3),
    Status.EN_ROUTE_TO_SCENE: (0.2, 1),
    Status.ON_SCENE: (5, 25),
    Status.EN_ROUTE_TO_HOSPITAL: (8, 20),
    Status.AT_HOSPITAL: (5, 30),
    Status.CLOSED: (20, 90),
}


def _severity(rnd: random.Random) -> float:
    band = rnd.random()
    if band < 0.25:
        return round(rnd.uniform(2.0, 4.9), 1)
    if band < 0.7:
        return round(rnd.uniform(5.0, 7.9), 1)
    return round(rnd.uniform(8.0, 10.0), 1)


def _ranked(hospitals, lat, lon, destination):
    ok = [h for h in hospitals if triage.accepts(h.trauma_level, destination)]
    return sorted(ok, key=lambda h: haversine_m(h.lat, h.lon, lat, lon))


def seed_history(db, n: int = 100, seed: int = 2026, now: datetime | None = None) -> int:
    if db.query(models.Incident).filter(models.Incident.trip_id.like(f"{PREFIX}%")).count():
        return 0
    now = now or datetime.utcnow()
    rnd = random.Random(seed)
    points = json.loads((DEMO_DATA_DIR / "egypt_road_points.json").read_text(encoding="utf-8"))
    drivers = db.query(models.DemoDriver).order_by(models.DemoDriver.code).all()
    hospitals = [h for h in db.query(models.Hospital).all() if h.is_active is not False]
    if not points or not drivers or not hospitals:
        return 0
    weights = [POPULATION.get(p["governorate"], 0.5) for p in points]

    for k in range(1, n + 1):
        p = rnd.choices(points, weights)[0]
        lat = p["lat"] + rnd.uniform(-0.002, 0.002)
        lon = p["lon"] + rnd.uniform(-0.002, 0.002)
        driver = rnd.choice(drivers)
        severity = _severity(rnd)
        destination = triage.destination_for(severity)
        day = now - timedelta(days=rnd.uniform(1, 179))
        created = day.replace(hour=rnd.choice(HOURS), minute=rnd.randint(0, 59), second=rnd.randint(0, 59), microsecond=0)
        if created > now - timedelta(hours=2):
            created = now - timedelta(days=1, hours=rnd.randint(0, 20))
        cancelled = rnd.random() < 0.06

        patient = models.PatientProfile(full_name=driver.full_name, age=driver.age, blood_type=driver.blood_type,
                                        gender=driver.gender, conditions=driver.conditions,
                                        medications=driver.medications, allergies=driver.allergies)
        db.add(patient)
        db.flush()
        incident = models.Incident(
            alert_id=f"alert-{rnd.getrandbits(32):08x}", trip_id=f"{PREFIX}{k:04d}", severity=severity,
            severity_source="ai", severity_confidence=round(rnd.uniform(0.62, 0.98), 2),
            severity_summary=f"{rnd.choice(MECHANISMS)} impact, {rnd.randint(40, 120)} km/h before the crash",
            mechanism=rnd.choice(MECHANISMS), lat=lat, lon=lon, governorate=p["governorate"],
            location_label=f"{p['road']}, {p['governorate']}", occurred_at=created, destination=destination.value,
            patient_id=patient.id, created_at=created, updated_at=created,
        )
        db.add(incident)
        db.flush()
        for i, c in enumerate(json.loads(driver.contacts_json)):
            db.add(models.EmergencyContact(incident_id=incident.id, full_name=c["full_name"], relation=c["relation"],
                                           phone=c["phone"], is_primary=c["is_primary"], position=i, created_at=created))

        t = created
        db.add(models.IncidentEvent(incident_id=incident.id, status=Status.DETECTED.value, note="crash detected by the app", created_at=t))
        ranked = _ranked(hospitals, lat, lon, destination)
        if cancelled or not ranked:
            t += timedelta(minutes=rnd.uniform(0.3, 2))
            db.add(models.IncidentEvent(incident_id=incident.id, status=Status.CANCELLED.value, note="driver confirmed they are safe", created_at=t))
            incident.status, incident.closed_at, incident.updated_at = Status.CANCELLED.value, t, t
            continue

        stage, idx = 1, 0
        if len(ranked) > 1 and rnd.random() < 0.14:
            first = ranked[0]
            t_off = t + timedelta(seconds=rnd.randint(5, 20))
            db.add(models.CaseOffer(incident_id=incident.id, hospital_id=first.id, stage=1, status="declined",
                                    offered_at=t_off, expires_at=t_off + timedelta(minutes=1.5),
                                    responded_at=t_off + timedelta(seconds=rnd.randint(10, 60)),
                                    responded_by=f"{first.code}@demo.hospital",
                                    distance_m=haversine_m(first.lat, first.lon, lat, lon)))
            stage, idx = 2, 1
        acceptor = ranked[idx]
        dist = haversine_m(acceptor.lat, acceptor.lon, lat, lon)
        offered = t + timedelta(seconds=rnd.randint(5, 30) + (60 if stage == 2 else 0))
        accepted = offered + timedelta(seconds=rnd.randint(15, 80))
        db.add(models.CaseOffer(incident_id=incident.id, hospital_id=acceptor.id, stage=stage, status="accepted",
                                offered_at=offered, expires_at=offered + timedelta(minutes=1.5), responded_at=accepted,
                                responded_by=f"{acceptor.code}@demo.hospital", distance_m=dist))
        eta = int(max(120, dist / (40 / 3.6)))
        incident.hospital_id, incident.accepted_at = acceptor.id, accepted
        incident.accepted_by = f"{acceptor.code}@demo.hospital"
        incident.distance_m, incident.eta_scene_seconds, incident.eta_hospital_seconds = dist, eta, eta

        t = accepted
        for status in HAPPY_PATH[1:]:
            lo, hi = STEP_MINUTES[status]
            if status is Status.ON_SCENE:
                t += timedelta(seconds=eta)
            t += timedelta(minutes=rnd.uniform(lo, hi))
            if status is Status.CONTACTS_NOTIFIED:
                t = min(t, accepted)  # contacts are alerted before the hospital answers
            db.add(models.IncidentEvent(incident_id=incident.id, status=status.value, created_at=t,
                                        at_scene=status is Status.ON_SCENE))
        incident.status, incident.closed_at, incident.updated_at = Status.CLOSED.value, t, t

    db.commit()
    return n
