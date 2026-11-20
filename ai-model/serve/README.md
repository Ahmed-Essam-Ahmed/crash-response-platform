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
