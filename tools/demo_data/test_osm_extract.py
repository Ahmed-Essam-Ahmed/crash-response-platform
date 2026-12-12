import os
import sys

sys.path.insert(0, os.path.dirname(__file__))

import osm_extract as ox  # noqa: E402


def _node(name, lat=30.05, lon=31.24, **tags):
    return {"type": "node", "lat": lat, "lon": lon, "tags": {"name": name, "amenity": "hospital", **tags}}


def test_trauma_level():
    assert ox.trauma_level_for("Kasr Al Ainy University Hospital", {}) == 3
    assert ox.trauma_level_for("Ain Shams General Hospital", {}) == 3
    assert ox.trauma_level_for("Imbaba Central Hospital", {}) == 2
    assert ox.trauma_level_for("El Salam District Hospital", {}) == 2
    assert ox.trauma_level_for("Dar El Fouad", {}) == 1


def test_drops_non_emergency_and_unnamed():
    els = [
        _node("Abbasia Psychiatric Hospital"),
        _node("Cairo Dental Hospital"),
        _node("Roaya Eye Hospital"),
        _node("Nile Fertility Center"),
        {"type": "node", "lat": 30.0, "lon": 31.2, "tags": {"amenity": "hospital"}},
        _node("Imbaba Central Hospital"),
    ]
    out = ox.parse_hospitals(els)
    assert [h["name"] for h in out] == ["Imbaba Central Hospital"]


def test_way_centre_and_arabic_fallback():
    els = [{"type": "way", "center": {"lat": 31.2, "lon": 29.92},
            "tags": {"amenity": "hospital", "name:ar": "مستشفى الإسكندرية العام"}}]
    out = ox.parse_hospitals(els)
    assert out[0]["name"] == "مستشفى الإسكندرية العام"
    assert out[0]["governorate"] == "Alexandria"
    assert out[0]["lat"] == 31.2


def test_codes_unique_across_governorates():
    els = [_node("Central Hospital", 30.04, 31.23), _node("Central Hospital", 31.2, 29.92)]
    codes = [h["code"] for h in ox.parse_hospitals(els)]
    assert len(set(codes)) == 2


def test_capacity_by_level():
    out = ox.parse_hospitals([
        _node("Kasr Al Ainy University Hospital"),
        _node("Imbaba Central Hospital", 30.07, 31.21),
        _node("Dar El Fouad", 30.02, 30.97),
    ])
    by = {h["trauma_level"]: h for h in out}
    assert 150 <= by[3]["beds_total"] <= 400 and 6 <= by[3]["ambulances_total"] <= 10
    assert 60 <= by[2]["beds_total"] <= 150 and 3 <= by[2]["ambulances_total"] <= 6
    assert 20 <= by[1]["beds_total"] <= 60 and 2 <= by[1]["ambulances_total"] <= 3


def test_governorate_for():
    assert ox.governorate_for(30.044, 31.236) == "Cairo"
    assert ox.governorate_for(31.20, 29.92) == "Alexandria"
    assert ox.governorate_for(27.18, 31.18) == "Asyut"


def test_sample_road_points():
    centres = {"Cairo": (30.04, 31.24), "Alexandria": (31.2, 29.92), "Aswan": (24.09, 32.9)}
    ways = []
    for gov, (lat, lon) in centres.items():
        for i in range(40):
            ways.append({"type": "way", "tags": {"highway": "primary", "name": f"{gov} Road {i}"},
                         "geometry": [{"lat": lat + i * 0.001, "lon": lon}, {"lat": lat + i * 0.001 + 0.0005, "lon": lon + 0.0005}]})
    pts = ox.sample_road_points(ways, per_governorate=25)
    per = {}
    for p in pts:
        per[p["governorate"]] = per.get(p["governorate"], 0) + 1
        assert 22 <= p["lat"] <= 31.7 and 24.7 <= p["lon"] <= 36.9
        assert p["road"]
    assert per and all(n <= 25 for n in per.values())
    assert set(per) == set(centres)


def test_drops_generic_and_eye_names():
    els = [_node("مستشفي"), _node("Hospital"), _node("Dar El Oyun Hospitals"), _node("Shaker Hospital")]
    assert [h["name"] for h in ox.parse_hospitals(els)] == ["Shaker Hospital"]
    rows = [{"name": "مستشفى"}, {"name": "Edfu General Hospital"}]
    assert [h["name"] for h in ox.clean(rows)] == ["Edfu General Hospital"]
