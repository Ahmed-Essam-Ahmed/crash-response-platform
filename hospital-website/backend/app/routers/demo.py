"""Demo mode endpoints (DEMO_MODE=on only; 404 otherwise).

- GET  /demo/scenario                 random driver + road point for the app's crash button
- GET  /demo/status                  is demo mode on (sign-in page)
- GET  /demo/control/hospitals        every active hospital with its live case counts
- GET  /demo/control/summary        live case totals (cases, not offers)
- POST /demo/control/open/{code}      sign the control room into that hospital's console
"""

import json
import random
import urllib.parse
import urllib.request

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import func
from sqlalchemy.orm import Session

from .. import config, models, serializers
from ..db import get_db
from ..deps import current_user, ingest_key
from ..domain.lifecycle import ACTIVE_STATUSES
from ..services import demo_seed

router = APIRouter(prefix="/demo", tags=["demo"])

_points: list[dict] | None = None


def _demo_on() -> None:
    if not config.DEMO_MODE:
        raise HTTPException(status_code=404, detail="Not Found")


def _control(user: models.User = Depends(current_user)) -> models.User:
    if user.role != demo_seed.CONTROL_ROLE:
        raise HTTPException(status_code=403, detail="control room only")
    return user


def _road_points() -> list[dict]:
    global _points
    if _points is None:
        _points = json.loads((config.DEMO_DATA_DIR / "egypt_road_points.json").read_text(encoding="utf-8"))
    return _points


def _snap(lat: float, lon: float) -> tuple[float, float]:
    """Nearest point on a real road (OSRM). Any failure keeps the raw point,
    which already lies on a road from the OpenStreetMap extract."""
    try:
        base = config.ROAD_ROUTER_URL.replace("/route/", "/nearest/")
        url = f"{base}/{lon:.6f},{lat:.6f}?" + urllib.parse.urlencode({"number": 1})
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "SafeDrive-demo"}), timeout=1) as r:
            loc = json.loads(r.read())["waypoints"][0]["location"]
            return float(loc[1]), float(loc[0])
    except Exception:  # noqa: BLE001
        return lat, lon


@router.get("/status", dependencies=[Depends(_demo_on)])
def status():
    """Lets the sign-in page offer the control room (404 when demo mode is off)."""
    return {"demo": True, "control_email": demo_seed.CONTROL_EMAIL}


@router.get("/scenario", dependencies=[Depends(_demo_on), Depends(ingest_key)])
def scenario(db: Session = Depends(get_db)):
    drivers = db.query(models.DemoDriver).all()
    points = _road_points()
    if not drivers or not points:
        raise HTTPException(status_code=503, detail="demo data not seeded")
    rnd = random.Random()
    d, p = rnd.choice(drivers), rnd.choice(points)
    lat, lon = _snap(p["lat"], p["lon"])
    return {
        "driver": {"code": d.code, "full_name": d.full_name, "age": d.age, "gender": d.gender,
                   "blood_type": d.blood_type, "conditions": d.conditions or "",
                   "medications": d.medications or "", "allergies": d.allergies or ""},
        "contacts": json.loads(d.contacts_json),
        "location": {"lat": lat, "lon": lon, "label": f"{p['road']}, {p['governorate']}", "governorate": p["governorate"]},
    }


@router.get("/control/hospitals", dependencies=[Depends(_demo_on)])
def control_hospitals(db: Session = Depends(get_db), _: models.User = Depends(_control)):
    active = dict(
        db.query(models.Incident.hospital_id, func.count(models.Incident.id))
        .filter(models.Incident.status.in_([s.value for s in ACTIVE_STATUSES]), models.Incident.hospital_id.isnot(None))
        .group_by(models.Incident.hospital_id).all()
    )
    pending = dict(
        db.query(models.CaseOffer.hospital_id, func.count(models.CaseOffer.id))
        .filter(models.CaseOffer.status == "pending").group_by(models.CaseOffer.hospital_id).all()
    )
    rows = [
        {"code": h.code, "name": h.name, "governorate": (h.address or "").split(", ")[-1], "trauma_level": h.trauma_level,
         "lat": h.lat, "lon": h.lon, "active_cases": active.get(h.id, 0), "pending_offers": pending.get(h.id, 0)}
        for h in db.query(models.Hospital).all() if h.is_active is not False
    ]
    rows.sort(key=lambda r: (-(r["active_cases"] + r["pending_offers"]), r["name"]))
    return rows


@router.get("/control/summary", dependencies=[Depends(_demo_on)])
def control_summary(db: Session = Depends(get_db), _: models.User = Depends(_control)):
    """Live CASE counts (a case broadcast to many hospitals counts once)."""
    active = [s.value for s in ACTIVE_STATUSES]
    q = db.query(func.count(models.Incident.id)).filter(models.Incident.status.in_(active))
    return {
        "active_cases": q.filter(models.Incident.hospital_id.isnot(None)).scalar() or 0,
        "waiting_cases": db.query(func.count(models.Incident.id))
        .filter(models.Incident.status.in_(active), models.Incident.hospital_id.is_(None)).scalar() or 0,
    }


@router.post("/control/open/{code}", dependencies=[Depends(_demo_on)])
def control_open(code: str, db: Session = Depends(get_db), _: models.User = Depends(_control)):
    from .auth import _issue

    hospital = db.query(models.Hospital).filter(func.lower(models.Hospital.code) == code.lower()).first()
    if hospital is None or hospital.is_active is False:
        raise HTTPException(status_code=404, detail="unknown hospital")
    user = demo_seed.ensure_staff_user(db, hospital)
    session = _issue(db, user)
    return {**session, "user": serializers.user_to_dict(user), "hospital": serializers.hospital_to_dict(hospital)}
