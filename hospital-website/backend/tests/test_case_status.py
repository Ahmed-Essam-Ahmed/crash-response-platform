"""The app reports a case and then follows it: POST /cases → GET status."""

import asyncio
import unittest

from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app import models
from app.config import INGEST_API_KEY
from app.db import get_db
from app.routers import cases
from app.services import dispatch, intake

KEY = {"X-Ingest-Key": INGEST_API_KEY}


class CaseStatusTest(unittest.TestCase):
    def setUp(self):
        engine = create_engine(
            "sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool
        )
        models.Base.metadata.create_all(bind=engine)
        self.db = sessionmaker(bind=engine)()
        app = FastAPI()
        app.include_router(cases.router)
        app.dependency_overrides[get_db] = lambda: self.db
        self.client = TestClient(app)

    def _case(self, **extra):
        payload = {"location": {"lat": 30.04, "lon": 31.24}, "severity": 7, **extra}
        return asyncio.run(intake.create_case(self.db, payload))

    def test_status_of_a_reported_case(self):
        incident = self._case()
        r = self.client.get(f"/cases/{incident.alert_id}/status", headers=KEY)
        self.assertEqual(r.status_code, 200)
        body = r.json()
        self.assertEqual(body["alert_id"], incident.alert_id)
        self.assertFalse(body["accepted"])  # no hospitals seeded
        self.assertIsNone(body["hospital"])
        self.assertIn(body["status"], {"contacts_notified", "detected", "cancelled"})

    def test_needs_the_ingest_key_and_a_real_id(self):
        incident = self._case()
        self.assertEqual(self.client.get(f"/cases/{incident.alert_id}/status").status_code, 401)
        self.assertEqual(self.client.get("/cases/nope/status", headers=KEY).status_code, 404)

    def test_contract_sex_field_is_stored(self):
        incident = self._case(patient={"name": "A", "sex": "female"})
        self.assertEqual(incident.patient.gender, "female")
        self.assertEqual(
            cases.PatientPayload(sex="male").model_dump(exclude_none=True), {"sex": "male"}
        )

    def _riverside(self):
        h = models.Hospital(code="riverside", name="Riverside Trauma Centre", lat=30.0480,
                            lon=31.2320, trauma_level=3, beds_total=4, ambulances_total=2)
        self.db.add(h)
        self.db.commit()
        dispatch.resize_fleet(self.db, h, 2)
        dispatch.set_availability(self.db, h, 2)
        self.db.commit()
        return h

    def test_status_says_who_the_case_was_offered_to(self):
        self._riverside()
        incident = self._case(location={"lat": 30.0482, "lon": 31.2322}, severity=9)
        body = self.client.get(f"/cases/{incident.alert_id}/status", headers=KEY).json()
        self.assertEqual(body["offered_to"], ["Riverside Trauma Centre"])
        self.assertEqual(body["offers"][0]["status"], "pending")
        self.assertEqual(body["destination"], "trauma_centre")
        self.assertIsNotNone(body["received_at"])

    def test_recent_lists_newest_first_and_needs_the_key(self):
        first = self._case()
        second = self._case()
        self.assertEqual(self.client.get("/cases/recent").status_code, 401)
        rows = self.client.get("/cases/recent?limit=5", headers=KEY).json()
        self.assertEqual([r["alert_id"] for r in rows], [second.alert_id, first.alert_id])
        self.assertEqual(rows[0]["offered_to"], [])  # no hospitals seeded

    def test_eligibility_explains_who_is_skipped(self):
        h = self._riverside()
        h.ambulances_available = 0
        self.db.commit()
        body = self.client.get(
            "/cases/eligibility?lat=30.0482&lon=31.2322&severity=9", headers=KEY
        ).json()
        self.assertEqual(body["destination"], "trauma_centre")
        self.assertEqual(body["offer_order"], [])
        self.assertEqual(body["nearest"][0]["hospital"], "Riverside Trauma Centre")
        self.assertIn("no free ambulances", body["nearest"][0]["why_not"])
