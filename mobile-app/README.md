# SafeDrive — merged app (Ahmed + Hazem)

One Flutter app: Hazem's screens, emergency workflow, storage and alerts,
running on Ahmed's two-stage detection engine and sensing parts, plugged in
behind the contract interfaces.

## What was merged (Nov 2026)

| Part | Owner | Where |
|---|---|---|
| Screens, emergency countdown/dispatch, storage, alerts, Test Mode UI | Hazem | `lib/presentation`, `lib/application/emergency`, `lib/services/storage`, `lib/services/notifications` |
| Two-stage detection engine (Stage 1 trigger, Stage 2 features + explainable Crash Confidence + 7 classes) | Ahmed | `lib/application/detection/crash_detector.dart`, `detection_config.dart` |
| Live sensor + replay shell around the engine | Hazem | `lib/application/detection/sensor_fusion_engine.dart` |
| Real GPS auto start/stop (replaces `MockDrivingDetector` in production) | Ahmed | `lib/services/driving/auto_driving_detector.dart` |
| Data logger for the dataset (Settings → Data logger) | Ahmed | `lib/services/logging`, `lib/presentation/data_logger` |
| AI model verdict: the model decides crash yes/no + severity; rules are the offline fallback | team decision | `lib/domain/severity/severity.dart`, `emergency_cubit.dart` |
| HTTP client for the ML teammate's model | Ahmed | `lib/services/severity/severity_model_api_client.dart` |
| Random Forest experiment on logged CSVs | Ahmed | `tools/train_rf.py` |

### The ML teammate's model

Build with `--dart-define=SEVERITY_API_URL=https://<server>` to use his model;
without it the app uses `MockSeverityModelClient`. Contract:
`POST <url>/assess` with `FeatureVector.toJson()` →
`{"is_crash": bool, "crash_probability": 0-1, "severity": "low|medium|high", "score": 0-1}`.

### Run

```
flutter pub get
flutter analyze
flutter test
flutter run
```

On the emulator the GPS speed is 0, so sessions never auto-start: use the
manual START DRIVING button on the home screen, or Test Mode.

---

# Hazem's original notes

## First run in VS Code (Windows)

Open **VS Code → File → Open Folder → `D:\grad project\safedrive`**, then open the
terminal (**Ctrl + `**) and run these one at a time:

```powershell
flutter --version
flutter create . --project-name safedrive --org com.safedrive --platforms android,ios
flutter pub get
flutter analyze
flutter test
flutter run
```

- `flutter create .` only **adds** the missing `android/` and `ios/` folders. It
  does not overwrite `lib/`, `test/` or `pubspec.yaml`.
- `flutter run` needs a phone (USB debugging on) or an Android emulator. Pick
  the device from the bottom-right of VS Code, or press **F5**.
- iOS builds need a Mac. The `ios/` folder is still created so the project
  stays cross-platform.

## What runs today

Everything uses **mocks**, so the app runs with no Firebase and no real
sensors yet.

| Screen | Status |
|---|---|
| Splash → Onboarding (6 pages: what it does, detection, permissions, countdown, contacts, privacy) | ✅ |
| Home dashboard (System / GPS / Motion / Contacts / Detection ON-OFF, manual start) | ✅ |
| Driving Mode (speed + status, opens automatically when driving starts) | ✅ (fake GPS speed) |
| Emergency contacts (max 5, add/edit/delete, drag to reorder priority) | ✅ |
| Settings (countdown 10–60 s, confidence threshold, detection on/off) | ✅ |

## Folder layout (file 02 §2)

```
lib/
  domain/          ← SHARED CONTRACT with Ahmed. Don't edit alone.
  application/     ← app_services.dart (wiring), later EmergencyController impl
  services/
    mocks/         ← fake DrivingDetector + DetectionEngine (until Ahmed's land)
    storage/       ← contacts + settings repos (in-memory → drift/Firestore)
  presentation/    ← screens + cubits (BLoC)
docs/contract-draft-for-ahmed.md   ← choices to confirm in Week 1
```

When Ahmed's real `DrivingDetector` / `DetectionEngine` are ready, only
`lib/application/app_services.dart` changes.

## Next steps (from 05-tasks-hazem)

1. Review `lib/domain/` with Ahmed (see `docs/contract-draft-for-ahmed.md`) and commit it together.
2. **Step 3**: Firebase project (`flutterfire configure`): Auth, Firestore schema, rules, FCM.
3. **Step 5**: permission flows (motion, location "Always", notifications) on Android + iOS.
4. **Step 6**: `EventRepository` with drift + Firestore sync.


## Connections (Nov 2026)
```
phone ──16 s window──► AI  POST /predict (:7001) ──crash?──► phone
phone ──confirmed crash──► hospital POST /cases (:8000) ──► nearest hospital
phone ◄──GET /cases/{id}/status── hospital           analytics (:8001) reads the same DB
```
| Piece | File |
|---|---|
| AI client | `lib/services/severity/crash_prediction_api_client.dart` |
| Hospital client + case payload | `lib/services/hospital/hospital_api_client.dart` |
| Severity 1–10 (impact physics; AI decides crash yes/no) | `lib/application/emergency/severity_scale.dart` |
| Medical profile (encrypted, sent only after a confirmed crash) | `lib/presentation/profile/medical_profile_screen.dart` |
| Wake sleeping servers at trip start | `lib/application/background/server_warmup.dart` |

Build flags: `AI_API_URL`, `HOSPITAL_API_URL`, `HOSPITAL_INGEST_KEY`.
Local run: `run_ai_server.bat` → `run_platform.bat` → `run_app_with_ai.bat`.
No URLs set / servers down → rule-based fallback; contacts are still alerted.
