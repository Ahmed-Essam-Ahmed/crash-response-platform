"""pytest test_server.py — checks /predict with a model in the same bundle
format train_random_forest.py saves ({"model","features","threshold"})."""
import joblib
import numpy as np
import pandas as pd
from fastapi.testclient import TestClient
from sklearn.ensemble import RandomForestClassifier

from server import FEATURES, Predictor, create_app, extract_features


def _event(crash, rng):
    n = 800
    g = rng.normal([0, 0, 1], 0.05, (n, 3))
    gyro = rng.normal(0, 3, (n, 3))
    speed = np.full(16, 60.0)
    if crash:
        g[300:305] += [4, 2, 0]
        gyro[300:330] += [0, 0, 150]
        speed[6:] = 0
    return g.tolist(), gyro.tolist(), speed.tolist()


def _bundle(tmp_path):
    rng = np.random.default_rng(0)
    rows, y = [], []
    for i in range(200):
        c = i % 2 == 0
        rows.append(extract_features(*_event(c, rng)))
        y.append(int(c))
    X = pd.DataFrame(rows)[FEATURES]
    model = RandomForestClassifier(n_estimators=20, random_state=42).fit(X, y)
    path = tmp_path / "rf.joblib"
    joblib.dump({"model": model, "features": FEATURES, "threshold": 0.190,
                 "model_version": "random_forest_v1"}, path)
    return path


def test_predict_with_model(tmp_path):
    client = TestClient(create_app(Predictor(str(_bundle(tmp_path)))))
    rng = np.random.default_rng(1)
    g, gy, sp = _event(True, rng)
    r = client.post("/predict", json={"gsensor": g, "gyro": gy, "gps_speed": sp})
    assert r.status_code == 200
    body = r.json()
    assert body["prediction"] == "crash" and body["is_crash"] is True
    assert body["model_version"] == "random_forest_v1"
    g, gy, sp = _event(False, rng)
    body = client.post("/predict", json={"gsensor": g, "gyro": gy, "gps_speed": sp}).json()
    assert body["prediction"] == "no_crash" and body["is_crash"] is False


def test_example_from_spec_and_validation():
    client = TestClient(create_app(Predictor(demo=True)))
    r = client.post("/predict", json={
        "gsensor": [[0.02, 0.15, 0.98], [0.04, 0.18, 1.01]],
        "gyro": [[1.2, -0.5, 0.8], [1.5, -0.6, 1.1]],
        "gps_speed": [65, 64, 60]})
    assert r.status_code == 200 and r.json()["is_crash"] is False
    assert r.json()["features"]["speed_drop"] == 5.0
    assert client.post("/predict", json={"gsensor": [], "gyro": [], "gps_speed": []}).status_code == 422
    assert client.post("/predict", json={"gsensor": [[1, 2]], "gyro": [[1, 2, 3]], "gps_speed": [1]}).status_code == 422


def test_phone_rate_is_resampled_to_training_length():
    """A 50 Hz phone window (800 rows) gives the same features as the same
    signal at the 100 Hz training rate (1600 rows)."""
    t50 = np.linspace(0, 16, 800)
    t100 = np.linspace(0, 16, 1600)

    def sig(t):
        a = 1 + 3 * np.exp(-((t - 6) ** 2) / 0.02)
        return np.stack([0 * t, 0 * t, a], axis=1).tolist()

    gyro50 = np.zeros((800, 3)).tolist()
    gyro100 = np.zeros((1600, 3)).tolist()
    f50 = extract_features(sig(t50), gyro50, [60] * 6 + [0] * 10)
    f100 = extract_features(sig(t100), gyro100, [60] * 6 + [0] * 10)
    assert abs(f50["accel_mean"] - f100["accel_mean"]) < 0.01
    assert abs(f50["accel_max"] - f100["accel_max"]) < 0.2
    assert f50["speed_drop"] == f100["speed_drop"] == 60


# --- decision log -----------------------------------------------------------

def _body(crash=True):
    g, gy, sp = _event(crash, np.random.default_rng(1))
    return {"gsensor": g, "gyro": gy, "gps_speed": sp}


def test_every_decision_is_logged_newest_first(tmp_path):
    from server import PredictionLog
    log = PredictionLog(path=tmp_path / "predictions.jsonl")
    client = TestClient(create_app(Predictor(str(_bundle(tmp_path))), log=log))
    r1 = client.post("/predict", json=_body(False)).json()
    r2 = client.post("/predict", json=_body(True), headers={"X-Source": "demo"}).json()
    rows = client.get("/logs?limit=10").json()
    assert len(rows) == 2
    assert rows[0]["source"] == "demo" and rows[1]["source"] == "app"
    assert rows[0]["prediction"] == r2["prediction"] and rows[1]["prediction"] == r1["prediction"]
    assert set(rows[0]["features"]) == set(FEATURES)
    assert rows[0]["threshold"] == 0.19
    assert rows[0]["rows_in"] == {"gsensor": 800, "gyro": 800, "gps_speed": 16}
    assert rows[0]["latency_ms"] >= 0
    assert (tmp_path / "predictions.jsonl").read_text().count("\n") == 2


def test_log_keeps_only_the_newest(tmp_path):
    from server import PredictionLog
    log = PredictionLog(max_items=3)
    for i in range(5):
        log.add({"n": i})
    assert [e["n"] for e in log.latest(10)] == [4, 3, 2]


def test_log_page_is_served():
    client = TestClient(create_app(Predictor(demo=True)))
    r = client.get("/")
    assert r.status_code == 200
    assert r.headers["content-type"].startswith("text/html")
    assert "SafeDrive AI" in r.text


def test_demo_mode_server_also_logs():
    client = TestClient(create_app(Predictor(demo=True)))
    client.post("/predict", json=_body(True))
    r = client.get("/logs")
    assert r.status_code == 200
    assert isinstance(r.json(), list) and len(r.json()) == 1
