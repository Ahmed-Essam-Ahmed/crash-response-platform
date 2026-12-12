"""100 past crashes for the analytics dashboard (demo mode)."""

import unittest
from datetime import datetime, timedelta

from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app import models
from app.config import DEMO_DATA_DIR
from app.domain.lifecycle import HAPPY_PATH, Status
from app.services import demo_history, demo_seed

NOW = datetime(2026, 12, 12, 12, 0, 0)


class DemoHistoryTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
        models.Base.metadata.create_all(bind=engine)
        cls.db = sessionmaker(bind=engine)()
        demo_seed.seed_hospitals(cls.db, DEMO_DATA_DIR / "egypt_hospitals.json")
        demo_seed.seed_drivers(cls.db, DEMO_DATA_DIR / "demo_drivers.json", phone="01000000000")
        cls.added = demo_history.seed_history(cls.db, n=100, seed=2026, now=NOW)
        cls.incidents = cls.db.query(models.Incident).filter(models.Incident.trip_id.like("seed-%")).all()

    def test_exactly_100_and_idempotent(self):
        self.assertEqual(self.added, 100)
        self.assertEqual(len(self.incidents), 100)
        self.assertEqual(demo_history.seed_history(self.db, n=100, seed=2026, now=NOW), 0)

    def test_all_finished_within_180_days(self):
        for i in self.incidents:
            self.assertIn(i.status, {Status.CLOSED.value, Status.CANCELLED.value})
            self.assertTrue(NOW - timedelta(days=180) <= i.created_at <= NOW)
            self.assertIsNotNone(i.closed_at)

    def test_closed_cases_have_full_story(self):
        closed = [i for i in self.incidents if i.status == Status.CLOSED.value]
        self.assertGreaterEqual(len(closed), 85)
        order = [s.value for s in HAPPY_PATH]
        for i in closed:
            self.assertIsNotNone(i.hospital_id)
            self.assertGreater(i.accepted_at, i.created_at)
            self.assertIsNotNone(i.patient_id)
            statuses = [e.status for e in sorted(i.events, key=lambda e: e.created_at)]
            self.assertGreaterEqual(len(statuses), 6)
            self.assertEqual(statuses, sorted(statuses, key=order.index))
            self.assertTrue(any(o.status == "accepted" for o in i.offers))

    def test_realistic_mix(self):
        sev = [i.severity for i in self.incidents]
        self.assertGreaterEqual(sum(s >= 8 for s in sev), 10)
        self.assertGreaterEqual(sum(s < 5 for s in sev), 10)
        declined = sum(1 for i in self.incidents if any(o.status == "declined" for o in i.offers))
        self.assertTrue(5 <= declined <= 25)
        self.assertGreaterEqual(len({i.governorate for i in self.incidents}), 10)

    def test_no_ambulance_left_busy(self):
        self.assertEqual(self.db.query(models.Ambulance).filter(models.Ambulance.incident_id.isnot(None)).count(), 0)

    def test_trauma_cases_went_to_trauma_centres(self):
        for i in self.incidents:
            if i.status == Status.CLOSED.value and i.severity >= 8:
                self.assertGreaterEqual(i.hospital.trauma_level, 3)


if __name__ == "__main__":
    unittest.main()
