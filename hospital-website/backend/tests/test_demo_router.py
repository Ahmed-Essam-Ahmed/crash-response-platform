"""/demo: random crash scenario for the app + the demo-only control room."""

import asyncio
import time
import unittest
from unittest import mock

from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app import config, models
from app.config import DEMO_DATA_DIR, INGEST_API_KEY
from app.db import get_db
from app.routers import auth, demo
from app.services import demo_seed, intake, offers

KEY = {"X-Ingest-Key": INGEST_API_KEY}


class DemoRouterTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
        models.Base.metadata.create_all(bind=engine)
        cls.db = sessionmaker(bind=engine)()
        demo_seed.seed_hospitals(cls.db, DEMO_DATA_DIR / "egypt_hospitals.json")
        demo_seed.seed_drivers(cls.db, DEMO_DATA_DIR / "demo_drivers.json", phone="01000000000")
        demo_seed.ensure_control_user(cls.db)
        app = FastAPI()
        app.include_router(auth.router)
        app.include_router(demo.router)
        app.dependency_overrides[get_db] = lambda: cls.db
        cls.client = TestClient(app)

    def setUp(self):
        p = mock.patch.object(config, "DEMO_MODE", True)
        p.start()
        self.addCleanup(p.stop)
        q = mock.patch.object(demo, "_snap", side_effect=lambda lat, lon: (lat, lon))
        q.start()
        self.addCleanup(q.stop)

    def _control_token(self):
        r = self.client.post("/auth/login", json={"email": "control@demo.safedrive", "password": "control123"})
        self.assertEqual(r.status_code, 200, r.text)
        return {"Authorization": f"Bearer {r.json()['token']}"}

    def test_everything_is_404_when_demo_mode_is_off(self):
        with mock.patch.object(config, "DEMO_MODE", False):
            self.assertEqual(self.client.get("/demo/scenario", headers=KEY).status_code, 404)
            self.assertEqual(self.client.get("/demo/control/hospitals").status_code, 404)
            self.assertEqual(self.client.post("/demo/control/open/x").status_code, 404)
            self.assertEqual(self.client.get("/demo/status").status_code, 404)
            r = self.client.post("/auth/login", json={"email": "control@demo.safedrive", "password": "control123"})
            self.assertEqual(r.status_code, 403)

    def test_status_tells_the_sign_in_page_demo_mode_is_on(self):
        r = self.client.get("/demo/status")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.json(), {"demo": True, "control_email": "control@demo.safedrive"})

    def test_scenario_has_driver_contacts_and_egypt_road_point(self):
        r = self.client.get("/demo/scenario", headers=KEY)
        self.assertEqual(r.status_code, 200)
        body = r.json()
        self.assertTrue(body["driver"]["full_name"])
        self.assertIn(body["driver"]["blood_type"], {"O+", "A+", "B+", "AB+", "O-", "A-", "B-", "AB-"})
        self.assertTrue(1 <= len(body["contacts"]) <= 3)
        self.assertTrue(all(c["phone"] == "01000000000" for c in body["contacts"]))
        loc = body["location"]
        self.assertTrue(22 <= loc["lat"] <= 31.7 and 24.7 <= loc["lon"] <= 36.9)
        self.assertTrue(loc["label"] and loc["governorate"])

    def test_scenario_needs_ingest_key(self):
        self.assertEqual(self.client.get("/demo/scenario").status_code, 401)

    def test_scenario_survives_road_router_down(self):
        mock.patch.stopall()
        with mock.patch.object(config, "DEMO_MODE", True), \
                mock.patch("urllib.request.urlopen", side_effect=OSError("no internet")):
            t = time.monotonic()
            r = self.client.get("/demo/scenario", headers=KEY)
            self.assertEqual(r.status_code, 200)
            self.assertLess(time.monotonic() - t, 1.5)

    def test_control_room_counts_cases_and_hides_hubs(self):
        hub = models.Hospital(code="demo-hub-99", name="Fake Hub", lat=30.05, lon=31.23, trauma_level=3,
                              beds_total=40, is_active=False)
        self.db.add(hub)
        self.db.commit()
        incident = asyncio.run(intake.create_case(self.db, {"location": {"lat": 30.0310, "lon": 31.2290}, "severity": 6}))
        target = incident.offers[0].hospital.code
        r = self.client.get("/demo/control/hospitals", headers=self._control_token())
        self.assertEqual(r.status_code, 200)
        rows = {h["code"]: h for h in r.json()}
        self.assertNotIn("demo-hub-99", rows)
        self.assertEqual(rows[target]["pending_offers"], 1)
        self.assertEqual(r.json()[0]["code"], target)  # busiest first

    def test_summary_counts_cases_not_offers(self):
        before = self.client.get("/demo/control/summary", headers=self._control_token()).json()
        asyncio.run(intake.create_case(self.db, {"location": {"lat": 30.0310, "lon": 31.2290}, "severity": 6}))
        after = self.client.get("/demo/control/summary", headers=self._control_token()).json()
        self.assertEqual(after["waiting_cases"], before["waiting_cases"] + 1)
        self.assertEqual(after["active_cases"], before["active_cases"])
        with mock.patch.object(config, "DEMO_MODE", False):
            self.assertEqual(self.client.get("/demo/control/summary").status_code, 404)

    def test_staff_cannot_use_control_room(self):
        h = self.db.query(models.Hospital).first()
        demo_seed.ensure_staff_user(self.db, h)
        r = self.client.post("/auth/login", json={"email": f"{h.code}@demo.hospital", "password": "hospital123",
                                                   "hospital_code": h.code})
        tok = {"Authorization": f"Bearer {r.json()['token']}"}
        self.assertEqual(self.client.post(f"/demo/control/open/{h.code}", headers=tok).status_code, 403)

    def test_open_hospital_without_users_signs_in(self):
        h = models.Hospital(code="new-cairo", name="New Hospital", lat=30.0, lon=31.3, trauma_level=1, beds_total=10)
        self.db.add(h)
        self.db.commit()
        r = self.client.post("/demo/control/open/new-cairo", headers=self._control_token())
        self.assertEqual(r.status_code, 200, r.text)
        me = self.client.get("/auth/me", headers={"Authorization": f"Bearer {r.json()['token']}"})
        self.assertEqual(me.json()["hospital"]["hospital_id"], "new-cairo")

    def test_remote_road_points_still_find_a_trauma_centre(self):
        import json
        pts = [p for p in json.loads((DEMO_DATA_DIR / "egypt_road_points.json").read_text(encoding="utf-8"))
               if p["governorate"] in {"New Valley", "South Sinai", "Red Sea", "Matrouh"}][:30]
        self.assertTrue(pts)
        for p in pts:
            probe = models.Incident(lat=p["lat"], lon=p["lon"], destination="trauma_centre")
            self.assertTrue(offers.eligible_hospitals(self.db, probe), p)


if __name__ == "__main__":
    unittest.main()
