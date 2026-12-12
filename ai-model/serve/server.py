"""SafeDrive AI service — Random Forest V1 behind POST /predict.

Same feature extraction as ai-model/scripts/extract_clean_features.py
(vector magnitude → 11 features), same frozen threshold (0.190).

Run:
    pip install -r requirements.txt
    python server.py --model path/to/random_forest_v1_final.joblib
    python server.py --demo        # no model yet: rule baseline accel_max >= 2.0 g

Port 7001 (team contract; the hospital backend uses 8000, analytics 8001).
The phone emulator reaches this PC at http://10.0.2.2:7001
A real phone on the same Wi-Fi uses http://<PC-IP>:7001
"""

import argparse
import collections
import json
import os
import threading
import time
from datetime import datetime
from pathlib import Path
from typing import List

import numpy as np
from fastapi import FastAPI, Header, HTTPException
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field

FEATURES = [
    "accel_max", "accel_mean", "accel_std",
    "gyro_max", "gyro_mean", "gyro_std",
    "speed_start", "speed_end", "speed_max", "speed_min", "speed_drop",
]
DEFAULT_THRESHOLD = 0.190

# Training windows (VZCrash): 16 s, g-sensor and gyro at 100 Hz, speed at 1 Hz.
TRAIN_IMU_ROWS = 1600
TRAIN_SPEED_ROWS = 16


class PredictRequest(BaseModel):
    gsensor: List[List[float]] = Field(..., description="[[x,y,z],...] in g")
    gyro: List[List[float]] = Field(..., description="[[x,y,z],...] in deg/s")
    gps_speed: List[float] = Field(..., description="km/h")


def resample(values, rows):
    """Linear resampling to the training length, so a phone at 50 Hz (or a
    window that is a little short/long) looks like a 100 Hz VZCrash window."""
    arr = np.asarray(values, dtype=np.float32)
    if len(arr) == rows:
        return arr
    if len(arr) == 1:
        return np.repeat(arr, rows, axis=0)
    src = np.linspace(0.0, 1.0, len(arr))
    dst = np.linspace(0.0, 1.0, rows)
    if arr.ndim == 1:
        return np.interp(dst, src, arr).astype(np.float32)
    return np.stack([np.interp(dst, src, arr[:, i]) for i in range(arr.shape[1])], axis=1).astype(
        np.float32
    )


def extract_features(gsensor, gyro, gps_speed, match_training=True):
    """Identical to the training feature extraction (after resampling)."""
    g = np.asarray(gsensor, dtype=np.float32)
    gy = np.asarray(gyro, dtype=np.float32)
    speed = np.asarray(gps_speed, dtype=np.float32)
    if match_training:
        g = resample(g, TRAIN_IMU_ROWS)
        gy = resample(gy, TRAIN_IMU_ROWS)
        speed = resample(speed, TRAIN_SPEED_ROWS)
    accel = np.linalg.norm(g, axis=1)
    gyro_mag = np.linalg.norm(gy, axis=1)
    return {
        "accel_max": float(accel.max()),
        "accel_mean": float(accel.mean()),
        "accel_std": float(accel.std()),
        "gyro_max": float(gyro_mag.max()),
        "gyro_mean": float(gyro_mag.mean()),
        "gyro_std": float(gyro_mag.std()),
        "speed_start": float(speed[0]),
        "speed_end": float(speed[-1]),
        "speed_max": float(speed.max()),
        "speed_min": float(speed.min()),
        "speed_drop": float(speed[0] - speed[-1]),
    }


class Predictor:
    def __init__(self, model_path=None, demo=False):
        self.demo = demo or not model_path
        if self.demo:
            self.model, self.features = None, FEATURES
            self.threshold, self.version = 0.5, "rule_baseline_demo"
            return
        import joblib
        bundle = joblib.load(model_path)
        self.model = bundle["model"]
        self.features = bundle.get("features", FEATURES)
        self.threshold = float(bundle.get("threshold", DEFAULT_THRESHOLD))
        self.version = bundle.get("model_version", "random_forest_v1")

    def predict(self, req: PredictRequest):
        feats = extract_features(req.gsensor, req.gyro, req.gps_speed)
        if self.demo:
            score = min(1.0, feats["accel_max"] / 4.0)  # 2 g → 0.5
        else:
            import pandas as pd
            row = pd.DataFrame([[feats[f] for f in self.features]], columns=self.features)
            score = float(self.model.predict_proba(row)[0][1])
        is_crash = score >= self.threshold
        return {
            "prediction": "crash" if is_crash else "no_crash",
            "is_crash": bool(is_crash),
            "crash_score": round(score, 4),
            "model_version": self.version,
            "features": feats,
            "input_rows": {"gsensor": len(req.gsensor), "gyro": len(req.gyro), "gps_speed": len(req.gps_speed)},
        }


class PredictionLog:
    """Every decision the model makes, newest first, for the log page.
    Kept in memory (last max_items) and appended to a JSON-lines file."""

    def __init__(self, max_items: int = 500, path: Path | None = None):
        self._items = collections.deque(maxlen=max_items)
        self._path = Path(path) if path else None
        self._lock = threading.Lock()

    def add(self, entry: dict) -> None:
        with self._lock:
            self._items.append(entry)
            if self._path:
                with self._path.open("a", encoding="utf-8") as f:
                    f.write(json.dumps(entry) + "\n")

    def latest(self, limit: int = 50) -> list:
        with self._lock:
            return list(reversed(self._items))[:limit]


def create_app(predictor: Predictor, log: PredictionLog | None = None) -> FastAPI:
    app = FastAPI(title="SafeDrive AI", version="1")
    log = log or PredictionLog()

    @app.get("/health")
    def health():
        return {"ok": True, "model_version": predictor.version, "threshold": predictor.threshold}

    @app.post("/predict")
    def predict(req: PredictRequest, x_source: str = Header(default="app")):
        if not req.gsensor or not req.gyro or not req.gps_speed:
            raise HTTPException(422, "gsensor, gyro and gps_speed must not be empty")
        if any(len(r) != 3 for r in req.gsensor) or any(len(r) != 3 for r in req.gyro):
            raise HTTPException(422, "gsensor and gyro rows must be [x, y, z]")
        t0 = time.perf_counter()
        out = predictor.predict(req)
        log.add({
            "ts": datetime.now().isoformat(timespec="seconds"),
            "source": (x_source or "app")[:20],
            "rows_in": out["input_rows"],
            "rows_used": {"imu": TRAIN_IMU_ROWS, "speed": TRAIN_SPEED_ROWS},
            "speed_before_kmh": round(float(req.gps_speed[0]), 1),
            "features": {k: round(v, 4) for k, v in out["features"].items()},
            "crash_score": out["crash_score"],
            "threshold": predictor.threshold,
            "prediction": out["prediction"],
            "model_version": predictor.version,
            "latency_ms": round((time.perf_counter() - t0) * 1000, 1),
        })
        return out

    @app.get("/logs")
    def logs(limit: int = 50):
        return log.latest(max(1, min(limit, 500)))

    @app.get("/", response_class=HTMLResponse)
    def page():
        return LOG_PAGE

    return app


LOG_PAGE = (Path(__file__).with_name("log_page.html")).read_text(encoding="utf-8") \
    if Path(__file__).with_name("log_page.html").exists() else "<h1>SafeDrive AI</h1>"


if __name__ == "__main__":
    import uvicorn

    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default=os.environ.get("MODEL_PATH"))
    ap.add_argument("--demo", action="store_true")
    ap.add_argument("--port", type=int, default=int(os.environ.get("PORT", "7001")))
    args = ap.parse_args()
    if not args.model and not args.demo:
        ap.error("give --model <random_forest_v1_final.joblib> or --demo")
    p = Predictor(args.model, args.demo)
    print(f"SafeDrive AI: {p.version}, threshold {p.threshold}")
    log_file = Path(args.model).with_name("predictions.jsonl") if args.model else None
    print(f"Decision log: http://localhost:{args.port}/")
    uvicorn.run(create_app(p, PredictionLog(path=log_file)), host="0.0.0.0", port=args.port)
