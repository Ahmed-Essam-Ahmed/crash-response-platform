"""Database store: read-only access to the hospital database.

Reads incidents, patients, events, hospitals, and offers. Derives region and
age buckets in a consistent shape so the analytics layer can remain simple.
Works against the local SQLite file or a managed Postgres via ``DATABASE_URL``.
"""

import threading
from pathlib import Path
import time
from typing import Any, Dict, List

from config import CACHE_TTL_SECONDS, DB_PATH, DEMO_TRIP_PREFIXES, MAX_INCIDENTS
from dbaccess import backend, connect, placeholder
from regions import region_for

_CACHE: Dict[str, dict] = {}
_CACHE_LOCK = threading.Lock()


def _db_signature(path) -> tuple:
    """Use the main DB and WAL file so new commits invalidate the cache."""
    parts = []
    for candidate in (path, path.with_name(f"{path.name}-wal")):
        try:
            stat = candidate.stat()
            parts.append((stat.st_mtime_ns, stat.st_size))
        except FileNotFoundError:
            parts.append(None)
    return tuple(parts)


def is_demo_trip(trip_id: Any) -> bool:
    value = str(trip_id or "")
    return any(value.startswith(prefix) for prefix in DEMO_TRIP_PREFIXES)


def clear_cache() -> None:
    with _CACHE_LOCK:
        _CACHE.clear()


def _incident_query(con):
    if backend() == "postgres":
        governorate = "i.governorate"
    else:
        columns = {row["name"] for row in con.execute("PRAGMA table_info(incidents)").fetchall()}
        governorate = "i.governorate" if "governorate" in columns else "NULL AS governorate"

    query = f"""
        SELECT i.alert_id, i.trip_id, i.severity, i.severity_source, i.severity_confidence,
               i.severity_summary, i.mechanism, i.lat, i.lon, {governorate},
               i.location_label, i.status, i.destination, i.hospital_id, i.patient_id,
               i.accepted_at, i.created_at, i.updated_at, i.closed_at, i.eta_scene_seconds,
               i.eta_hospital_seconds, i.distance_m,
               p.full_name, p.age, p.blood_type, p.gender,
               p.conditions, p.medications, p.allergies, p.notes,
               h.code AS hospital_code, h.name AS hospital_name
        FROM incidents i
        LEFT JOIN patient_profiles p ON p.id = i.patient_id
        LEFT JOIN hospitals h ON h.id = i.hospital_id
        ORDER BY i.created_at DESC, i.id DESC
    """
    params: tuple = ()
    if MAX_INCIDENTS > 0:
        query += f" LIMIT {placeholder()}"
        params = (MAX_INCIDENTS,)
    return query, params


def _execute(con, query: str, params: tuple = ()):
    if params:
        return con.execute(query, params)
    return con.execute(query)


def load(db_path: str | Path | None = None) -> List[Dict[str, Any]]:
    path = None
    if backend() == "postgres":
        cache_key = "postgres"
        signature = None
    else:
        path = (db_path or DB_PATH)
        from pathlib import Path

        path = Path(path)
        if not path.exists():
            return []
        cache_key = str(path)
        signature = _db_signature(path)

    now = time.monotonic()
    with _CACHE_LOCK:
        cached = _CACHE.get(cache_key)
        if (
            cached is not None
            and cached["signature"] == signature
            and now - cached["loaded_at"] < CACHE_TTL_SECONDS
        ):
            return cached["incidents"]

    with connect(path) as con:
        query, params = _incident_query(con)
        rows = _execute(con, query, params).fetchall()

    incidents: List[Dict[str, Any]] = []
    for r in rows:
        inc = dict(r)
        # normalize
        inc["severity"] = float(inc.get("severity") or 0.0)
        inc["age"] = inc.get("age")
        inc["data_origin"] = "synthetic_demo" if is_demo_trip(inc.get("trip_id")) else "live"
        # governorate (stored at intake when known, otherwise nearest centre)
        stored = inc.get("governorate")
        if isinstance(stored, str) and stored.strip():
            region = stored.strip()
        else:
            try:
                region = region_for(float(inc["lat"]), float(inc["lon"]))
            except Exception:
                region = None
        inc["governorate"] = region
        inc["region"] = region
        # age group
        ag = None
        try:
            a = int(inc["age"]) if inc["age"] not in (None, "") else None
            if a is not None:
                for gname, gmin, gmax in [
                    ("0-17", 0, 17),
                    ("18-25", 18, 25),
                    ("26-40", 26, 40),
                    ("41-60", 41, 60),
                    ("61+", 61, 200),
                ]:
                    if gmin <= a <= gmax:
                        ag = gname
                        break
        except Exception:
            pass
        inc["age_group"] = ag
        incidents.append(inc)

    # load events
    event_map = load_events(path)
    for inc in incidents:
        inc["events"] = event_map.get(inc["alert_id"], [])

    # load offers (for advanced timing if desired)
    offer_map = load_offers(path)
    for inc in incidents:
        inc["offers"] = offer_map.get(inc["alert_id"], [])

    with _CACHE_LOCK:
        _CACHE[cache_key] = {
            "signature": signature,
            "loaded_at": time.monotonic(),
            "incidents": incidents,
        }
    return incidents


def load_events(db_path: str | Path | None = None) -> Dict[str, List[Dict[str, Any]]]:
    from pathlib import Path

    path = None
    if backend() != "postgres":
        path = Path(db_path or DB_PATH)
        if not path.exists():
            return {}
    with connect(path) as con:
        rows = con.execute(
            """
            SELECT e.id, e.incident_id, e.status, e.note, e.at_scene, e.created_at,
                   i.alert_id
            FROM incident_events e
            JOIN incidents i ON i.id = e.incident_id
            ORDER BY e.incident_id, e.created_at, e.id
            """
        ).fetchall()
    out: Dict[str, List[Dict[str, Any]]] = {}
    for r in rows:
        out.setdefault(str(r["alert_id"]), []).append(dict(r))
    return out


def load_offers(db_path: str | Path | None = None) -> Dict[str, List[Dict[str, Any]]]:
    from pathlib import Path

    path = None
    if backend() != "postgres":
        path = Path(db_path or DB_PATH)
        if not path.exists():
            return {}
    with connect(path) as con:
        rows = con.execute(
            """
            SELECT o.id, o.incident_id, o.hospital_id, o.stage, o.status,
                   o.offered_at, o.expires_at, o.responded_at, o.responded_by,
                   i.alert_id
            FROM case_offers o
            JOIN incidents i ON i.id = o.incident_id
            ORDER BY o.incident_id, o.offered_at, o.id
            """
        ).fetchall()
    out: Dict[str, List[Dict[str, Any]]] = {}
    for r in rows:
        out.setdefault(str(r["alert_id"]), []).append(dict(r))
    return out
