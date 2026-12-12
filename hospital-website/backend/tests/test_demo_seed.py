"""Demo mode seeding: Egypt hospitals with logins, drivers, fake hubs off."""

import json
import tempfile
import unittest
from pathlib import Path

from sqlalchemy import create_engine, text
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app import migrations, models, security
from app.services import demo_seed, offers

HOSPITALS = [
    {"code": "kasr-al-ainy-cairo", "name": "Kasr Al Ainy University Hospital", "name_ar": None,
     "governorate": "Cairo", "lat": 30.0310, "lon": 31.2290, "trauma_level": 3, "beds_total": 300, "ambulances_total": 8},
    {"code": "imbaba-central-giza", "name": "Imbaba Central Hospital", "name_ar": None,
     "governorate": "Giza", "lat": 30.0760, "lon": 31.2090, "trauma_level": 2, "beds_total": 90, "ambulances_total": 4},
    {"code": "aswan-general-aswan", "name": "Aswan General Hospital", "name_ar": None,
     "governorate": "Aswan", "lat": 24.0890, "lon": 32.8990, "trauma_level": 3, "beds_total": 200, "ambulances_total": 6},
]
DRIVERS = [
    {"code": "drv-001", "full_name": "Mariam Adel", "age": 34, "gender": "female", "blood_type": "A+",
     "conditions": "Asthma", "medications": "Salbutamol inhaler as needed", "allergies": "None known",
     "contacts": [{"full_name": "Hoda Adel", "relation": "Mother", "phone": "{TEAM_PHONE}", "is_primary": True}]},
]


def _files():
    d = Path(tempfile.mkdtemp())
    (d / "h.json").write_text(json.dumps(HOSPITALS))
    (d / "d.json").write_text(json.dumps(DRIVERS))
    return d / "h.json", d / "d.json"


class DemoSeedTest(unittest.TestCase):
    def setUp(self):
        self.engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
        models.Base.metadata.create_all(bind=self.engine)
        self.db = sessionmaker(bind=self.engine)()
        self.hosp_path, self.drv_path = _files()

    def test_hospitals_seeded_once_with_logins_and_fleet(self):
        self.assertEqual(demo_seed.seed_hospitals(self.db, self.hosp_path), 3)
        self.assertEqual(demo_seed.seed_hospitals(self.db, self.hosp_path), 0)
        h = self.db.query(models.Hospital).filter_by(code="kasr-al-ainy-cairo").one()
        self.assertEqual(h.trauma_level, 3)
        self.assertEqual(len(h.ambulances), 8)
        self.assertEqual(h.spare_ambulances, 8)
        self.assertIsNotNone(h.registry_id)
        user = self.db.query(models.User).filter_by(email="kasr-al-ainy-cairo@demo.hospital").one()
        self.assertEqual(user.hospital_id, h.id)
        self.assertTrue(security.verify_password("hospital123", user.password_salt, user.password_hash))

    def test_hubs_deactivated_and_skipped_by_offers(self):
        hub = models.Hospital(code="demo-hub-06", name="Cairo Emergency Hospital", lat=30.0444, lon=31.2357,
                              trauma_level=3, beds_total=40, ambulances_total=2, ambulances_available=2)
        self.db.add(hub)
        self.db.commit()
        self.assertEqual(demo_seed.deactivate_hubs(self.db), 1)
        self.assertFalse(hub.is_active)
        incident = models.Incident(alert_id="a1", trip_id="t1", lat=30.0444, lon=31.2357, destination="trauma_centre")
        self.assertNotIn(hub, [h for h, _ in offers.eligible_hospitals(self.db, incident)])

    def test_drivers_get_team_phone_once(self):
        self.assertEqual(demo_seed.seed_drivers(self.db, self.drv_path, phone="01000000000"), 1)
        self.assertEqual(demo_seed.seed_drivers(self.db, self.drv_path, phone="01000000000"), 0)
        d = self.db.query(models.DemoDriver).one()
        contacts = json.loads(d.contacts_json)
        self.assertEqual(contacts[0]["phone"], "01000000000")
        self.assertEqual(d.blood_type, "A+")

    def test_empty_team_phone_leaves_no_placeholder(self):
        with self.assertLogs("uvicorn.error", level="WARNING"):
            demo_seed.seed_drivers(self.db, self.drv_path, phone="")
        contacts = json.loads(self.db.query(models.DemoDriver).one().contacts_json)
        self.assertEqual(contacts[0]["phone"], "")

    def test_restart_with_team_phone_fixes_contacts_seeded_without_it(self):
        with self.assertLogs("uvicorn.error", level="WARNING"):
            demo_seed.seed_drivers(self.db, self.drv_path, phone="")
        self.assertEqual(demo_seed.seed_drivers(self.db, self.drv_path, phone="01000000000"), 0)
        contacts = json.loads(self.db.query(models.DemoDriver).one().contacts_json)
        self.assertEqual({c["phone"] for c in contacts}, {"01000000000"})

    def test_staff_user_created_on_demand(self):
        h = models.Hospital(code="x-cairo", name="X Hospital", lat=30.0, lon=31.2, trauma_level=1)
        self.db.add(h)
        self.db.commit()
        u1 = demo_seed.ensure_staff_user(self.db, h)
        u2 = demo_seed.ensure_staff_user(self.db, h)
        self.assertEqual(u1.id, u2.id)
        self.assertEqual(u1.email, "x-cairo@demo.hospital")


class DemoMigrationTest(unittest.TestCase):
    def test_old_database_gets_is_active_and_driver_table(self):
        engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
        models.Base.metadata.create_all(bind=engine)
        with engine.begin() as conn:
            conn.execute(text("DROP TABLE demo_drivers"))
            conn.execute(text("ALTER TABLE hospitals DROP COLUMN is_active"))
        migrations.apply(engine)
        with engine.begin() as conn:
            cols = {r[1] for r in conn.execute(text("PRAGMA table_info(hospitals)"))}
            tables = {r[0] for r in conn.execute(text("SELECT name FROM sqlite_master WHERE type='table'"))}
        self.assertIn("is_active", cols)
        self.assertIn("demo_drivers", tables)


if __name__ == "__main__":
    unittest.main()
