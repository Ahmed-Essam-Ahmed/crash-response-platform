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
from app.services import intake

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
