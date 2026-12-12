"""Demo mode seeding (DEMO_MODE=on only).

Everything here is idempotent: a restart adds nothing that is already there.
- Egypt's hospitals (from OpenStreetMap, app/data/egypt_hospitals.json) as
  registry entries + hospitals, each with a staff login <code>@demo.hospital.
- 50 fictional drivers whose emergency contacts all point at the team number.
- The synthetic "Emergency Hospital" hubs are taken out of case offers.
"""

import json
import logging
from pathlib import Path

from .. import models, security
from ..domain.naming import normalize
from . import dispatch

log = logging.getLogger("uvicorn.error")

DEMO_PASSWORD = "hospital123"
HUB_PREFIX = "demo-hub-"
_hash_cache: tuple[str, str] | None = None


def _demo_hash() -> tuple[str, str]:
    """One PBKDF2 for every demo login: hundreds of hospitals would otherwise
    take minutes to seed, and they all share the same published password."""
    global _hash_cache
    if _hash_cache is None:
        _hash_cache = security.hash_password(DEMO_PASSWORD)
    return _hash_cache


def staff_email(hospital: models.Hospital) -> str:
    return f"{hospital.code}@demo.hospital"


def ensure_staff_user(db, hospital: models.Hospital) -> models.User:
    email = staff_email(hospital)
    user = db.query(models.User).filter(models.User.email == email).first()
    if user is None:
        salt, digest = _demo_hash()
        user = models.User(hospital_id=hospital.id, email=email, full_name=f"{hospital.name} Dispatch",
                           password_hash=digest, password_salt=salt, role="staff")
        db.add(user)
        db.commit()
    return user


CONTROL_EMAIL = "control@demo.safedrive"
CONTROL_PASSWORD = "control123"
CONTROL_ROLE = "demo_control"


def ensure_control_user(db) -> models.User:
    user = db.query(models.User).filter(models.User.email == CONTROL_EMAIL).first()
    if user is None:
        salt, digest = security.hash_password(CONTROL_PASSWORD)
        user = models.User(hospital_id=None, email=CONTROL_EMAIL, full_name="Demo control room",
                           password_hash=digest, password_salt=salt, role=CONTROL_ROLE)
        db.add(user)
        db.commit()
    return user


def seed_hospitals(db, path: Path) -> int:
    rows = json.loads(Path(path).read_text(encoding="utf-8"))
    existing = {code for (code,) in db.query(models.Hospital.code).all()}
    added = 0
    for row in rows:
        if row["code"] in existing:
            continue
        reg = (
            db.query(models.RegistryHospital)
            .filter(models.RegistryHospital.name_normalized == normalize(row["name"]),
                    models.RegistryHospital.governorate == row["governorate"])
            .first()
        )
        if reg is None:
            reg = models.RegistryHospital(name=row["name"], name_normalized=normalize(row["name"]),
                                          name_ar=row.get("name_ar"), governorate=row["governorate"],
                                          lat=row["lat"], lon=row["lon"], source="osm")
            db.add(reg)
            db.flush()
        elif db.query(models.Hospital).filter(models.Hospital.registry_id == reg.id).first():
            continue  # this building already has a tenant
        hospital = models.Hospital(code=row["code"], name=row["name"], lat=row["lat"], lon=row["lon"],
                                   address=f"{row['name']}, {row['governorate']}", registry_id=reg.id,
                                   trauma_level=row["trauma_level"], beds_total=row["beds_total"],
                                   beds_occupied=0, current_load=0, is_active=True)
        db.add(hospital)
        db.flush()
        dispatch.resize_fleet(db, hospital, row["ambulances_total"])
        dispatch.sync_availability(db, hospital)
        existing.add(row["code"])
        added += 1
    db.commit()
    for hospital in db.query(models.Hospital).filter(models.Hospital.code.in_([r["code"] for r in rows])).all():
        ensure_staff_user(db, hospital)
    return added


def seed_drivers(db, path: Path, phone: str) -> int:
    if not phone:
        log.warning("DEMO_CONTACT_PHONE is not set: demo drivers' contacts have no phone number")
    have = {d.code: d for d in db.query(models.DemoDriver).all()}
    added = 0
    for row in json.loads(Path(path).read_text(encoding="utf-8")):
        contacts = [{**c, "phone": c.get("phone", "").replace("{TEAM_PHONE}", phone)} for c in row["contacts"]]
        existing = have.get(row["code"])
        if existing is not None:
            # Seeded earlier without (or with another) team phone: bring the contacts up to date.
            if phone and existing.contacts_json != json.dumps(contacts, ensure_ascii=False):
                existing.contacts_json = json.dumps(contacts, ensure_ascii=False)
            continue
        db.add(models.DemoDriver(code=row["code"], full_name=row["full_name"], age=row["age"], gender=row["gender"],
                                 blood_type=row.get("blood_type"), conditions=row.get("conditions"),
                                 medications=row.get("medications"), allergies=row.get("allergies"),
                                 contacts_json=json.dumps(contacts, ensure_ascii=False)))
        added += 1
    db.commit()
    return added


def deactivate_hubs(db) -> int:
    hubs = db.query(models.Hospital).filter(models.Hospital.code.like(f"{HUB_PREFIX}%"),
                                            models.Hospital.is_active.is_(True)).all()
    for h in hubs:
        h.is_active = False
    db.commit()
    return len(hubs)


def seed_all(db, data_dir: Path, phone: str) -> dict:
    ensure_control_user(db)
    counts = {
        "hubs_off": deactivate_hubs(db),
        "hospitals": seed_hospitals(db, data_dir / "egypt_hospitals.json"),
        "drivers": seed_drivers(db, data_dir / "demo_drivers.json", phone),
    }
    from . import demo_history

    counts["history"] = demo_history.seed_history(db)
    log.info("demo seed: %s", counts)
    return counts
