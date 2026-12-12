// Composition root: the ONE place that decides which implementation backs each
// interface. Production now runs Ahmed's AutoDrivingDetector (real GPS auto
// start/stop) and the ML teammate's model when SEVERITY_API_URL is set.

import 'package:flutter/foundation.dart';

import '../domain/domain.dart';
import '../services/demo/demo_scenario_client.dart';
import '../services/driving/auto_driving_detector.dart';
import '../services/hospital/hospital_api_client.dart';
import '../services/location/location_provider.dart';
import '../services/mocks/mock_driving_detector.dart';
import '../services/mocks/mock_severity_client.dart';
import '../services/notifications/alert_dispatcher.dart';
import '../services/notifications/composite_dispatcher.dart';
import '../services/notifications/crash_alert_notifier.dart';
import '../services/notifications/device_sms_dispatcher.dart';
import '../services/notifications/queued_dispatcher.dart';
import '../services/notifications/telegram_dispatcher.dart';
import '../services/notifications/twilio_dispatcher.dart';
import '../services/permissions/permission_service.dart';
import '../services/severity/crash_prediction_api_client.dart';
import '../services/severity/severity_model_api_client.dart';
import '../services/storage/contacts_repository.dart';
import '../services/storage/database.dart';
import '../services/storage/event_repository_memory.dart';
import '../services/storage/medical_profile_repository.dart';
import '../services/storage/persistent_repositories.dart';
import '../services/storage/settings_repository.dart';
import '../services/storage/sql_event_store.dart';
import 'background/server_warmup.dart';
import 'background/session_recorder.dart';
import 'demo/demo_crash_generator.dart';
import 'demo/demo_crash_runner.dart';
import 'demo/demo_override.dart';
import 'detection/sensor_fusion_engine.dart';
import 'test_mode/scenario_runner.dart';

class AppServices {
  AppServices({
    required this.drivingDetector,
    required this.detectionEngine,
    required this.scenarios,
    required this.monitor,
    required this.severityModel,
    required this.events,
    required this.contacts,
    required this.settings,
    required this.location,
    required this.dispatcher,
    required this.permissions,
    required this.medical,
    this.hospital,
    this.crashAlert = const NoopCrashAlertNotifier(),
    this.sessions,
    this.demo,
    this.demoOverride,
    this.onInit,
    this.onDispose,
  });

  /// The real app: SQLite storage, encrypted contacts, offline alert queue +
  /// background sync, live sensor engine. Falls back to [mock] on web.
  factory AppServices.production() {
    if (kIsWeb) return AppServices.mock();
    final db = SafeDriveDb.open();
    final detector = AutoDrivingDetector(); // Ahmed: real GPS auto start/stop
    // Demo builds (DEMO_MODE=true): a demo crash swaps in the seeded driver's
    // location, profile and contacts for that one emergency only.
    final override = demoModeEnabled ? DemoOverride() : null;
    final LocationProvider gps = GeolocatorLocationProvider();
    final loc = override == null ? gps : DemoAwareLocationProvider(gps, override);
    final engine = SensorFusionEngine(
      driving: detector,
      onReplaySpeed: detector.overrideSpeed,
      locate: loc.current,
    );
    final store = SqlEventStore(db); // remote: FirestoreSink once Firebase is on
    final settings = SqlSettingsRepository(db);
    final contacts = SecureContactsRepository(PlatformSecretStore());
    final medical = SecureMedicalProfileRepository(PlatformSecretStore());
    final ContactsRepository contactsView =
        override == null ? contacts : DemoAwareContactsRepository(contacts, override);
    final MedicalProfileRepository medicalView =
        override == null ? medical : DemoAwareMedicalProfileRepository(medical, override);
    // Hospital platform (POST /cases) via --dart-define=HOSPITAL_API_URL / _INGEST_KEY.
    final hospital = HospitalApiClient.isConfigured
        ? HospitalApiClient(HospitalApiClient.configuredUrl, HospitalApiClient.configuredKey)
        : null;
    final warmup = ServerWarmup(detector, [
      CrashPredictionApiClient.configuredUrl,
      HospitalApiClient.configuredUrl,
    ]);
    final queued = QueuedAlertDispatcher(_pickDispatcher(), db);
    final sync = SyncService(retry: [queued.flush, store.syncPending]);
    SessionRecorder? recorder;
    final demo = override != null && HospitalApiClient.isConfigured
        ? _demoRunner(engine, override)
        : null;

    return AppServices(
      drivingDetector: detector,
      detectionEngine: engine,
      scenarios: engine,
      monitor: engine,
      // AI model V1 (POST /predict, raw sensors) via --dart-define=AI_API_URL.
      severityModel: CrashPredictionApiClient.isConfigured
          ? CrashPredictionApiClient(CrashPredictionApiClient.configuredUrl)
          : SeverityModelApiClient.isConfigured
              ? SeverityModelApiClient(SeverityModelApiClient.configuredUrl)
              : MockSeverityModelClient(),
      events: store,
      sessions: store,
      contacts: contactsView,
      settings: settings,
      location: loc,
      dispatcher: queued,
      permissions: PlatformPermissionService(),
      medical: medicalView,
      hospital: hospital,
      demo: demo,
      demoOverride: override,
      crashAlert: kIsWeb ? const NoopCrashAlertNotifier() : LocalCrashAlertNotifier(),
      onInit: () async {
        await settings.load();
        await contacts.load();
        await medical.load();
        recorder = SessionRecorder(detector, store);
        sync.start();
      },
      onDispose: () {
        override?.dispose();
        warmup.dispose();
        medical.dispose();
        sync.dispose();
        recorder?.dispose();
        detector.dispose();
        engine.dispose();
        store.dispose();
        settings.dispose();
        contacts.dispose();
        db.close();
      },
    );
  }

  /// Everything in memory — tests, web preview.
  factory AppServices.mock({
    LocationProvider? location,
    AlertDispatcher? dispatcher,
    PermissionService? permissions,
    CrashAlertNotifier? crashAlert,
  }) {
    final detector = MockDrivingDetector();
    final loc = location ?? GeolocatorLocationProvider();
    final engine = SensorFusionEngine(
      driving: detector,
      onReplaySpeed: detector.overrideSpeed,
      locate: loc.current,
    );
    final events = InMemoryEventRepository();
    final contacts = InMemoryContactsRepository();
    final settings = InMemorySettingsRepository();
    final medical = InMemoryMedicalProfileRepository();
    return AppServices(
      drivingDetector: detector,
      detectionEngine: engine,
      scenarios: engine,
      monitor: engine,
      severityModel: MockSeverityModelClient(),
      events: events,
      contacts: contacts,
      settings: settings,
      location: loc,
      dispatcher: dispatcher ?? _pickDispatcher(),
      permissions: permissions ?? (kIsWeb ? AllowAllPermissionService() : PlatformPermissionService()),
      medical: medical,
      crashAlert: crashAlert ?? const NoopCrashAlertNotifier(),
      onDispose: () {
        medical.dispose();
        detector.dispose();
        engine.dispose();
        events.dispose();
        contacts.dispose();
        settings.dispose();
      },
    );
  }

  /// "Simulate crash": website scenario → AI-checked recording → replay.
  static DemoCrashRunner _demoRunner(SensorFusionEngine engine, DemoOverride override) {
    final ai = CrashPredictionApiClient.isConfigured
        ? CrashPredictionApiClient(CrashPredictionApiClient.configuredUrl, source: 'demo')
        : null;
    return DemoCrashRunner(
      fetch: DemoScenarioClient(
        baseUrl: HospitalApiClient.configuredUrl,
        ingestKey: HospitalApiClient.configuredKey,
      ).fetch,
      generator: DemoCrashGenerator(
        aiCheck: ai == null
            ? null
            : (samples) async {
                try {
                  return await ai.isCrash(SensorWindow(
                    id: 'demo-check',
                    eventTime: samples.first.timestamp.add(Duration(
                        milliseconds: (DemoCrashGenerator.eventAtSec * 1000).round())),
                    samples: samples,
                  ));
                } catch (_) {
                  return null; // AI down: the replay still goes through the app's own check
                }
              },
      ),
      replay: (samples) => engine.runSamples(samples),
      override: override,
    );
  }

  /// Automatic alert channels (keys from secrets.json, see README):
  ///   Telegram bot (free)                        ─┐ run together
  ///   SIM SMS + call (free, Android) → Twilio    ─┘ (Twilio only if SIM fails)
  ///   none of them → one-tap SMS composer / call buttons.
  static AlertDispatcher _pickDispatcher() {
    final telegram = TelegramConfig.fromEnvironment;
    const twilio = TwilioConfig.fromEnvironment;
    final phoneChain = <AlertDispatcher>[
      if (MethodChannelTelephony.isSupportedPlatform) DeviceSmsDispatcher(),
      if (twilio.isConfigured) TwilioAlertDispatcher(twilio),
    ];
    final channels = <AlertDispatcher>[
      if (telegram.isConfigured) TelegramAlertDispatcher(telegram),
      if (phoneChain.length == 1) phoneChain.single,
      if (phoneChain.length > 1) FallbackAlertDispatcher(phoneChain),
    ];
    if (channels.isEmpty) return LocalOnlyAlertDispatcher();
    if (channels.length == 1) return channels.single;
    return CompositeAlertDispatcher(channels);
  }

  final DrivingDetector drivingDetector;
  final DetectionEngine detectionEngine;
  final ScenarioRunner scenarios;
  final DetectionMonitor monitor;
  final SeverityModelClient severityModel;
  final LocalEventStore events;
  final SessionStore? sessions;
  final ContactsRepository contacts;
  final SettingsRepository settings;
  final LocationProvider location;
  final AlertDispatcher dispatcher;
  final PermissionService permissions;
  final MedicalProfileRepository medical;

  /// Hospital platform client; null when HOSPITAL_API_URL is not set.
  final HospitalApiClient? hospital;

  /// Demo builds only (DEMO_MODE=true + hospital URL set); null otherwise.
  final DemoCrashRunner? demo;
  final DemoOverride? demoOverride;

  /// Wakes the phone over the lock screen when a crash countdown starts.
  final CrashAlertNotifier crashAlert;
  final Future<void> Function()? onInit;
  final void Function()? onDispose;

  /// Splash-time initialisation: open DB, load settings + contacts, start the
  /// session recorder and background sync. Later: Firebase.initializeApp.
  Future<void> init() async {
    final started = DateTime.now();
    await onInit?.call();
    // Keep the splash visible briefly so it does not flash.
    final left = const Duration(milliseconds: 1200) - DateTime.now().difference(started);
    if (left > Duration.zero) await Future<void>.delayed(left);
  }

  void dispose() => onDispose?.call();
}
