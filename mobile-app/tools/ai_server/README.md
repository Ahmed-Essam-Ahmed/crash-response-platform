# SafeDrive AI server — `POST /predict`

Random Forest V1 (Omar's model) behind the API the app calls.
Feature extraction and threshold (0.190) are copied 1:1 from
`ai-model/scripts/extract_clean_features.py` / `finalize_random_forest_v1.py`.

## Run
1. Copy `models/random_forest_v1_final.joblib` here.
2. Double-click `run_ai_server.bat` (repo root). Without the file it runs
   in **demo** mode (rule baseline, `model_version: rule_baseline_demo`).
3. Double-click `run_app_with_ai.bat`.
4. Check: http://localhost:7001/health

## What the app sends (≈16 s: 6 s before the trigger, 10 s after)
```json
{"gsensor": [[x,y,z],...],   // g, incl. gravity, phone rate (~50 Hz)
 "gyro":    [[x,y,z],...],   // deg/s, same rate
 "gps_speed": [v,...]}       // km/h, 1 per second
```
Response: `{"prediction","is_crash","crash_score","model_version","features"}`.

## Model facts (checked with Omar's real model, Nov 2026)
- File: `random_forest_v1_final.joblib` (237 MB, 300 trees, threshold 0.190,
  saved with scikit-learn 1.9 → `scikit-learn==1.9.1` is pinned). Needs about
  **600 MB RAM** once loaded.
- Training rate: VZCrash windows are 1600 g-sensor + 1600 gyro rows (100 Hz)
  and 16 speed values (1 Hz) per 16 s. The phone now records at 100 Hz, and the
  server resamples any window to 1600/16 rows, so 50 Hz test data matches too.
- Crash position in the window does not matter (tested 2–12 s before the
  trigger: same answers) — the 11 features are whole-window statistics.
- App Test-Mode scenarios through the real model: severe 0.92 and rollover
  0.92 → crash; normal, hard braking, pothole (0.14), sharp turn → no crash.
  A phone drop scores 0.21 (the model never saw phones fall), but the app's
  free-fall rule filters drops before the AI is asked.
- Latency: ~60 ms per request (≈200 KB body).

Tests: `pytest test_server.py`
