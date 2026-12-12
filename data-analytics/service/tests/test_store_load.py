"""The store must import and read a hospital database file (regression: Path import)."""

import os
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))


class StoreLoadTest(unittest.TestCase):
    def test_load_reads_incidents_from_sqlite_file(self):
        import store

        path = os.path.join(tempfile.mkdtemp(), "h.db")
        con = sqlite3.connect(path)
        con.executescript(
            """
            CREATE TABLE patient_profiles (id INTEGER PRIMARY KEY, full_name TEXT, age INTEGER, blood_type TEXT,
              gender TEXT, conditions TEXT, medications TEXT, allergies TEXT, notes TEXT, created_at TEXT);
            CREATE TABLE hospitals (id INTEGER PRIMARY KEY, code TEXT, name TEXT, lat REAL, lon REAL, trauma_level INTEGER);
            CREATE TABLE incidents (id INTEGER PRIMARY KEY, alert_id TEXT, trip_id TEXT, severity REAL,
              severity_source TEXT, severity_confidence REAL, severity_summary TEXT, mechanism TEXT,
              route_outbound TEXT, route_inbound TEXT, lat REAL, lon REAL, governorate TEXT, location_label TEXT,
              occurred_at TEXT, status TEXT, destination TEXT, hospital_id INTEGER, patient_id INTEGER,
              accepted_at TEXT, accepted_by TEXT, broadcast_open INTEGER, detection TEXT, impact_factors TEXT,
              eta_scene_seconds INTEGER, eta_hospital_seconds INTEGER, distance_m REAL, created_at TEXT,
              updated_at TEXT, closed_at TEXT);
            CREATE TABLE incident_events (id INTEGER PRIMARY KEY, incident_id INTEGER, status TEXT, note TEXT,
              at_scene INTEGER, created_at TEXT);
            CREATE TABLE case_offers (id INTEGER PRIMARY KEY, incident_id INTEGER, hospital_id INTEGER, stage INTEGER,
              status TEXT, offered_at TEXT, expires_at TEXT, responded_at TEXT, responded_by TEXT, distance_m REAL);
            CREATE TABLE emergency_contacts (id INTEGER PRIMARY KEY, incident_id INTEGER, full_name TEXT, relation TEXT,
              phone TEXT, email TEXT, is_primary INTEGER, position INTEGER, created_at TEXT);
            INSERT INTO incidents (alert_id, trip_id, severity, lat, lon, governorate, status, destination, created_at, updated_at)
              VALUES ('alert-1', 'seed-0001', 8.5, 30.04, 31.23, 'Cairo', 'closed', 'trauma_centre', '2026-11-01 10:00:00', '2026-11-01 11:00:00');
            """
        )
        con.commit()
        con.close()
        store.clear_cache()
        rows = store.load(path)
        self.assertEqual([r["alert_id"] for r in rows], ["alert-1"])


if __name__ == "__main__":
    unittest.main()
