"""Egypt hospitals + road points from OpenStreetMap, for SafeDrive demo mode.

Run once on a machine with internet:
    python tools/demo_data/osm_extract.py
Writes hospital-website/backend/app/data/egypt_hospitals.json and
egypt_road_points.json. The pure functions below are unit-tested offline.
"""

import json
import math
import random
import re
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

OVERPASS_URLS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
    "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
]
OUT_DIR = Path(__file__).resolve().parents[2] / "hospital-website" / "backend" / "app" / "demo_data"

# Governorate capitals (lat, lon): the nearest one names a point's governorate.
GOVERNORATE_CAPITALS = {
    "Cairo": (30.0444, 31.2357),
    "Giza": (30.0131, 31.2089),
    "Alexandria": (31.2001, 29.9187),
    "Qalyubia": (30.4667, 31.1833),
    "Sharqia": (30.5877, 31.5020),
    "Dakahlia": (31.0409, 31.3785),
    "Gharbia": (30.7865, 31.0004),
    "Monufia": (30.5540, 31.0100),
    "Beheira": (31.0341, 30.4682),
    "Kafr El Sheikh": (31.1107, 30.9388),
    "Damietta": (31.4165, 31.8133),
    "Port Said": (31.2653, 32.3019),
    "Ismailia": (30.5965, 32.2715),
    "Suez": (29.9668, 32.5498),
    "Fayoum": (29.3084, 30.8428),
    "Beni Suef": (29.0661, 31.0994),
    "Minya": (28.1099, 30.7503),
    "Asyut": (27.1783, 31.1859),
    "Sohag": (26.5591, 31.6957),
    "Qena": (26.1551, 32.7160),
    "Luxor": (25.6872, 32.6396),
    "Aswan": (24.0889, 32.8998),
    "Red Sea": (27.2579, 33.8116),
    "New Valley": (25.4390, 30.5586),
    "Matrouh": (31.3543, 27.2373),
    "North Sinai": (31.1316, 33.7984),
    "South Sinai": (28.2364, 33.6254),
}

EXCLUDE = re.compile(r"psychiatr|mental|dental|dentist|\beye\b|ophthalm|fertility|ivf|veterinar|cosmetic|"
                     r"dermatolog|\boyun\b|ramad|نفسي|أسنان|عيون|رمد|بيطري", re.I)
GENERIC = re.compile(r"^\s*(hospital|مستشف[ىي]|مستشفيات|clinic)\s*$", re.I)
LEVEL3 = re.compile(r"universit|general|main|teaching|military|جامع|عام|تعليمي", re.I)
LEVEL2 = re.compile(r"central|district|مركزي", re.I)
CAPACITY = {3: ((150, 400), (6, 10)), 2: ((60, 150), (3, 6)), 1: ((20, 60), (2, 3))}
EGYPT_BBOX = (22.0, 31.7, 24.7, 36.9)


def _km(a_lat, a_lon, b_lat, b_lon):
    p = math.pi / 180
    h = (math.sin((b_lat - a_lat) * p / 2) ** 2
         + math.cos(a_lat * p) * math.cos(b_lat * p) * math.sin((b_lon - a_lon) * p / 2) ** 2)
    return 12742 * math.asin(math.sqrt(h))


def governorate_for(lat: float, lon: float) -> str:
    return min(GOVERNORATE_CAPITALS, key=lambda g: _km(lat, lon, *GOVERNORATE_CAPITALS[g]))


def trauma_level_for(name: str, tags: dict) -> int:
    text = f"{name} {tags.get('name:en', '')} {tags.get('name:ar', '')}"
    if LEVEL3.search(text):
        return 3
    if LEVEL2.search(text):
        return 2
    return 1


def slug(name: str, governorate: str) -> str:
    base = re.sub(r"[^a-z0-9]+", "-", f"{name} {governorate}".lower()).strip("-")
    return base or "hospital"


def _in_egypt(lat, lon):
    s, n, w, e = EGYPT_BBOX
    return s <= lat <= n and w <= lon <= e


def parse_hospitals(elements: list[dict]) -> list[dict]:
    rnd = random.Random(2026)
    out, used = [], set()
    for el in elements:
        tags = el.get("tags") or {}
        name = (tags.get("name:en") or tags.get("name") or tags.get("name:ar") or "").strip()
        lat = el.get("lat", (el.get("center") or {}).get("lat"))
        lon = el.get("lon", (el.get("center") or {}).get("lon"))
        if not name or lat is None or lon is None or not _in_egypt(lat, lon):
            continue
        if GENERIC.match(name):
            continue
        if EXCLUDE.search(f"{name} {tags.get('name:ar', '')} {tags.get('healthcare:speciality', '')}"):
            continue
        gov = governorate_for(lat, lon)
        code = slug(name, gov)
        if not re.search(r"[a-z0-9]", code.replace("-", "")) or code in used:
            code = f"{code}-{len(out) + 1}" if code in used else f"hospital-{len(out) + 1}"
        used.add(code)
        level = trauma_level_for(name, tags)
        (b0, b1), (a0, a1) = CAPACITY[level]
        out.append({
            "code": code, "name": name, "name_ar": tags.get("name:ar"), "governorate": gov,
            "lat": round(lat, 6), "lon": round(lon, 6), "trauma_level": level,
            "beds_total": rnd.randint(b0, b1), "ambulances_total": rnd.randint(a0, a1),
        })
    return out


def clean(rows: list[dict]) -> list[dict]:
    """Re-apply the name filters to an already extracted list."""
    return [r for r in rows if not GENERIC.match(r["name"]) and not EXCLUDE.search(r["name"])]


def sample_road_points(ways: list[dict], per_governorate: int = 25) -> list[dict]:
    rnd = random.Random(2026)
    by_gov: dict[str, list[dict]] = {}
    for w in ways:
        geom = w.get("geometry") or []
        if len(geom) < 2:
            continue
        tags = w.get("tags") or {}
        p = geom[len(geom) // 2]
        lat, lon = p["lat"], p["lon"]
        if not _in_egypt(lat, lon):
            continue
        road = tags.get("name:en") or tags.get("name") or tags.get("ref") or f"{tags.get('highway', 'main')} road"
        gov = governorate_for(lat, lon)
        by_gov.setdefault(gov, []).append({"lat": round(lat, 6), "lon": round(lon, 6), "road": road, "governorate": gov})
    out = []
    for gov in sorted(by_gov):
        pts = by_gov[gov]
        rnd.shuffle(pts)
        out.extend(pts[:per_governorate])
    return out


def _overpass(query: str) -> dict:
    """Public Overpass servers are often busy (502/504/429): try each mirror, twice."""
    data = urllib.parse.urlencode({"data": query}).encode()
    last = None
    for attempt in range(2):
        for url in OVERPASS_URLS:
            try:
                req = urllib.request.Request(url, data=data, headers={"User-Agent": "SafeDrive-demo/1.0"})
                with urllib.request.urlopen(req, timeout=300) as r:
                    return json.loads(r.read())
            except Exception as e:  # noqa: BLE001
                last = e
                print(f"  {url} failed ({e}); trying next", flush=True)
        time.sleep(20)
    raise RuntimeError(f"all Overpass mirrors failed: {last}")


def main(out_dir: Path = OUT_DIR) -> int:
    global OUT_DIR
    OUT_DIR = out_dir
    area = 'area["ISO3166-1"="EG"][admin_level=2]->.eg;'
    hosp = _overpass(f'[out:json][timeout:240];{area}nwr["amenity"="hospital"](area.eg);out center tags;')
    roads = _overpass(f'[out:json][timeout:280];{area}way["highway"~"^(trunk|primary)$"](area.eg);out geom tags;')
    hospitals = parse_hospitals(hosp.get("elements", []))
    points = sample_road_points(roads.get("elements", []), per_governorate=25)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    (OUT_DIR / "egypt_hospitals.json").write_text(json.dumps(hospitals, ensure_ascii=False, indent=1), encoding="utf-8")
    (OUT_DIR / "egypt_road_points.json").write_text(json.dumps(points, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"hospitals: {len(hospitals)}  road points: {len(points)}  ->  {OUT_DIR}")
    return 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1]) if len(sys.argv) > 1 else OUT_DIR))
