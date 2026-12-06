from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field, field_validator
from sqlalchemy.orm import Session

from .. import models, serializers
from ..db import get_db
from ..deps import ingest_key
from ..domain import geo, lifecycle, triage
from ..services import intake, offers

router = APIRouter(prefix="/cases", tags=["cases"])

SEVERITY_MIN = 1.0
SEVERITY_MAX = 10.0


class EmergencyContactPayload(BaseModel):
    name: str | None = None
    full_name: str | None = None
    relation: str | None = None
    relationship: str | None = None
    phone: str | None = None
    phone_number: str | None = None
    mobile: str | None = None
    email: str | None = None
    primary: bool = False
    is_primary: bool = False


class PatientPayload(BaseModel):
    name: str | None = None
    age: int | None = Field(default=None, ge=0, le=130)
    blood_type: str | None = None
    sex: str | None = None  # canonical (contracts/README.md); mapped to gender
    gender: str | None = None
    conditions: list[str] | None = None
    medications: list[str] | None = None
    allergies: list[str] | None = None
    notes: str | None = None


class CasePayload(BaseModel):
    trip_id: str | None = None
    severity: float = 5.0
    severity_source: str | None = None
    severity_confidence: float | None = Field(default=None, ge=0, le=1)
    severity_summary: str | None = None
    mechanism: str | None = None
    governorate: str | None = None
    location: dict
    location_label: str | None = None
    occurred_at: str | None = None
    patient: PatientPayload | None = None
    emergency_contacts: list[EmergencyContactPayload] | None = None
    detection: dict | None = None
    impact_factors: dict | None = None

    @field_validator("severity")
    @classmethod
    def _clamp_severity(cls, value: float) -> float:
        return max(SEVERITY_MIN, min(SEVERITY_MAX, float(value)))


@router.post("", status_code=201, dependencies=[Depends(ingest_key)])
async def report_case(payload: CasePayload, db: Session = Depends(get_db)):
    """Intake for the mobile app and the AI model. Offers the case to the
    nearest eligible hospital rather than assigning it outright."""
    if "lat" not in payload.location or "lon" not in payload.location:
        raise HTTPException(status_code=422, detail="location needs lat and lon")
    incident = await intake.create_case(db, payload.model_dump(exclude_none=True))
    return serializers.incident_to_dict(incident, include_events=False)


def _offer_summary(offer) -> dict:
    return {
        "hospital": offer.hospital.name if offer.hospital else None,
        "status": offer.status,
        "stage": offer.stage,
        "distance_m": round(offer.distance_m) if offer.distance_m is not None else None,
        "offered_at": serializers._iso(offer.offered_at),
        "expires_at": serializers._iso(offer.expires_at),
    }


def case_summary(incident) -> dict:
    """Delivery receipt for one case: received, offered to whom, accepted by whom."""
    hospital = incident.hospital
    offers = sorted(incident.offers, key=lambda o: (o.offered_at or incident.created_at, o.id))
    return {
        "alert_id": incident.alert_id,
        "received_at": serializers._iso(incident.created_at),
        "severity": incident.severity,
        "destination": incident.destination,
        "location": {"lat": incident.lat, "lon": incident.lon},
        "status": incident.status,
        "status_step": lifecycle.step_index(incident.status),
        "accepted": incident.hospital_id is not None,
        "hospital": None
        if hospital is None
        else {"name": hospital.name, "lat": hospital.lat, "lon": hospital.lon},
        "offered_to": [o.hospital.name for o in offers if o.status == "pending" and o.hospital],
        "offers": [_offer_summary(o) for o in offers],
        "eta_scene_seconds": incident.eta_scene_seconds,
        "updated_at": serializers._iso(incident.updated_at),
    }


@router.get("/recent", dependencies=[Depends(ingest_key)])
def recent_cases(limit: int = 10, db: Session = Depends(get_db)):
    """Last cases received, newest first — lets the app team confirm delivery
    and see which hospital each case was offered to, without a hospital login."""
    rows = (
        db.query(models.Incident)
        .order_by(models.Incident.id.desc())
        .limit(max(1, min(limit, 50)))
        .all()
    )
    return [case_summary(i) for i in rows]


@router.get("/eligibility", dependencies=[Depends(ingest_key)])
def eligibility(lat: float, lon: float, severity: float = 9.0, limit: int = 8, db: Session = Depends(get_db)):
    """Why a case at (lat, lon) goes where it goes: the nearest hospitals with
    their trauma level, free beds and free ambulances, whether each can take
    the case, and the order offers would actually be made in."""
    severity = max(SEVERITY_MIN, min(SEVERITY_MAX, severity))
    destination = triage.destination_for(severity)
    rows = []
    for h in db.query(models.Hospital).all():
        reasons = []
        if not triage.accepts(h.trauma_level, destination):
            reasons.append(f"trauma level {h.trauma_level} too low for {destination.value}")
        if h.free_beds <= 0:
            reasons.append("no free beds")
        if h.spare_ambulances <= 0:
            reasons.append("no free ambulances")
        rows.append({
            "hospital": h.name,
            "code": h.code,
            "lat": h.lat,
            "lon": h.lon,
            "straight_m": round(geo.haversine_m(h.lat, h.lon, lat, lon)),
            "trauma_level": h.trauma_level,
            "free_beds": h.free_beds,
            "free_ambulances": h.spare_ambulances,
            "eligible": not reasons,
            "why_not": reasons,
        })
    rows.sort(key=lambda r: r["straight_m"])
    probe = models.Incident(lat=lat, lon=lon, destination=destination.value)
    order = [h.name for h, _ in offers.eligible_hospitals(db, probe)]
    return {
        "severity": severity,
        "destination": destination.value,
        "offer_order": order[: max(1, min(limit, 50))],
        "nearest": rows[: max(1, min(limit, 50))],
    }


@router.get("/{alert_id}/status", dependencies=[Depends(ingest_key)])
def case_status(alert_id: str, db: Session = Depends(get_db)):
    """What the phone shows the driver after reporting: which hospital the case
    is offered to, whether one has taken it, and how far the ambulance is."""
    incident = db.query(models.Incident).filter(models.Incident.alert_id == alert_id).first()
    if incident is None:
        raise HTTPException(status_code=404, detail="unknown alert_id")
    return case_summary(incident)
