# AI serving — `POST /predict`

Random Forest V1 behind the API the mobile app calls. Features and threshold
are copied 1:1 from `scripts/extract_clean_features.py` and
`scripts/finalize_random_forest_v1.py`.

```bash
pip install -r requirements.txt
python server.py --model ../models/random_forest_v1_final.joblib   # port 7001
python server.py --demo                                            # no model yet
pytest test_server.py
```

Request: `{"gsensor": [[x,y,z],...] (g), "gyro": [[x,y,z],...] (deg/s), "gps_speed": [...] (km/h)}`
Response: `{"prediction", "is_crash", "crash_score", "model_version", "features"}`

## Facts checked with the real model (Nov 2026)
- Saved with scikit-learn 1.9 (pinned `==1.9.1`); ~600 MB RAM once loaded.
- Trained on 1600 g-sensor/gyro rows (100 Hz) + 16 speed values per 16 s.
  The server resamples any input to that length (phones may send 50 Hz).
- Where the crash sits inside the 16 s does not change the answer.
- App scenarios: severe 0.92 / rollover 0.92 → crash; pothole 0.14, braking,
  turn, normal → no crash. ~60 ms per request.
