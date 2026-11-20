"""Hospitals are ranked by road driving time, and each hospital gets a short
offer window while the final broadcast keeps the long one."""

import unittest
from datetime import datetime, timedelta

from app import config
from app.services import offers, routing

from .test_offers import make_db, make_incident, seed


class RoadRankingTest(unittest.TestCase):
    def setUp(self):
        self.db = make_db()
        self.near, self.mid, self.far = seed(self.db)
        routing.clear_cache()
        self._enabled = routing.ROAD_RANKING_ENABLED
        self._fetch = routing._fetch_table
        routing.ROAD_RANKING_ENABLED = True

    def tearDown(self):
        routing.ROAD_RANKING_ENABLED = self._enabled
        routing._fetch_table = self._fetch
        routing.clear_cache()

    def test_road_time_beats_straight_line(self):
        # Straight-line nearest is "near"; by road it is the slowest (river).
        def fake(scene_lat, scene_lon, origins):
            near = (round(self.near.lat, 4), round(self.near.lon, 4))
            return [
                (1800.0, 9000.0) if (round(lat, 4), round(lon, 4)) == near else (300.0, 2500.0)
                for lat, lon in origins
            ]

        routing._fetch_table = fake
        created = offers.open_case(self.db, make_incident(self.db))
        self.assertNotEqual(created[0].hospital_id, self.near.id)
        self.assertEqual(created[0].distance_m, 2500.0)  # road metres stored

    def test_router_down_keeps_straight_line_order(self):
        def down(*a, **k):
            raise OSError("router down")

        routing._fetch_table = down
        created = offers.open_case(self.db, make_incident(self.db))
        self.assertEqual(created[0].hospital_id, self.near.id)

    def test_unreachable_hospital_goes_after_timed_ones(self):
        def fake(scene_lat, scene_lon, origins):
            return [None] + [(600.0 + i, 5000.0) for i in range(len(origins) - 1)]

        routing._fetch_table = fake
        ranked = offers.eligible_hospitals(self.db, make_incident(self.db))
        self.assertEqual(ranked[-1][0].id, self.near.id)


class OfferWindowTest(unittest.TestCase):
    def setUp(self):
        self.db = make_db()
        seed(self.db)

    def test_each_hospital_gets_a_short_window(self):
        self.assertLessEqual(config.OFFER_WINDOW_MINUTES, 2)
        before = datetime.utcnow()
        created = offers.open_case(self.db, make_incident(self.db))
        window = created[0].expires_at - before
        self.assertLessEqual(window, timedelta(minutes=config.OFFER_WINDOW_MINUTES, seconds=5))

    def test_broadcast_keeps_the_long_window(self):
        incident = make_incident(self.db)
        before = datetime.utcnow()
        created = offers._broadcast(self.db, incident, offers.eligible_hospitals(self.db, incident))
        self.assertTrue(created)
        self.assertGreaterEqual(
            created[0].expires_at - before,
            timedelta(minutes=config.BROADCAST_WINDOW_MINUTES) - timedelta(seconds=5),
        )
