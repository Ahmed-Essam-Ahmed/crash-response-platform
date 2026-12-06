import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../application/app_services.dart';
import '../../services/permissions/permission_service.dart';
import '../app.dart';
import '../theme.dart';

/// Shown once after onboarding and from Settings. Every deny path is handled:
/// the app keeps working in a degraded mode and says exactly what is missing.
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key, this.fromOnboarding = false});

  final bool fromOnboarding;

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> with WidgetsBindingObserver {
  final _states = <AppPermission, PermState>{};

  /// Related permissions are asked together under one tile, so the user
  /// sees 3 tiles on Android (Location, Notifications, SMS & calls) instead
  /// of one per OS permission. A tile is hidden when none of its permissions
  /// exist on this platform (Motion is iPhone only).
  static const _groups = [
    (
      perms: [AppPermission.location, AppPermission.backgroundLocation],
      icon: Icons.location_on_outlined,
      title: 'Location',
      why: 'Sends your position to your contacts after an accident and notices '
          'you are driving with the screen off. Choose "Allow all the time".',
      ifDenied: 'Without "all the time", start driving mode manually; '
          'without location, alerts have no map link.',
    ),
    (
      perms: [AppPermission.notifications],
      icon: Icons.notifications_active_outlined,
      title: 'Notifications',
      why: 'Shows the emergency countdown even if the app is in the background.',
      ifDenied: 'Without it, the alarm only appears while the app is open.',
    ),
    (
      perms: [AppPermission.motion],
      icon: Icons.vibration,
      title: 'Motion & fitness',
      why: 'Reads the motion sensors to detect an impact.',
      ifDenied: 'Without it, crashes cannot be detected.',
    ),
    (
      perms: [AppPermission.sms, AppPermission.phone],
      icon: Icons.sos_outlined,
      title: 'Emergency SMS & call',
      why: 'After a crash, texts your location to your contacts and calls '
          'the first one automatically.',
      ifDenied: 'Without it, someone has to tap the SMS / call buttons on the '
          'emergency screen.',
    ),
  ];

  PermissionService get _svc => context.read<AppServices>().permissions;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from the system Settings page → re-read.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    for (final p in AppPermission.values) {
      final s = await _svc.status(p);
      if (!mounted) return;
      setState(() => _states[p] = s);
    }
  }

  List<AppPermission> _applicable(List<AppPermission> perms) =>
      [for (final p in perms) if (_states[p] != PermState.notApplicable) p];

  static bool _isOk(PermState? s) => s == PermState.granted || s == PermState.limited;

  Future<void> _ask(List<AppPermission> perms) async {
    final todo = [for (final p in _applicable(perms)) if (!_isOk(_states[p])) p];
    if (todo.any((p) => _states[p] == PermState.permanentlyDenied)) {
      await _svc.openSettings();
      return;
    }
    for (final p in todo) {
      final s = await _svc.request(p);
      if (!mounted) return;
      setState(() => _states[p] = s);
      // Location: no point asking "all the time" after "while using" was refused.
      if (!_isOk(s) && p == AppPermission.location) break;
    }
  }

  void _done() {
    if (widget.fromOnboarding) {
      Navigator.of(context).pushReplacementNamed(Routes.home);
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Permissions'),
        automaticallyImplyLeading: !widget.fromOnboarding,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Text(
              'SafeDrive works best with these. You can change them any time in Settings.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            for (final g in _groups)
              if (_applicable(g.perms).isNotEmpty) _tile(g),
            const SizedBox(height: 20),
            FilledButton(onPressed: _done, child: Text(widget.fromOnboarding ? 'Continue' : 'Done')),
          ],
        ),
      ),
    );
  }

  Widget _tile(
    ({
      List<AppPermission> perms,
      IconData icon,
      String title,
      String why,
      String ifDenied,
    }) g,
  ) {
    final (:perms, :icon, :title, :why, :ifDenied) = g;
    final states = [for (final p in perms) _states[p]];
    final loading = states.contains(null);
    final mine = _applicable(perms);
    final ok = !loading && mine.every((p) => _isOk(_states[p]));
    final blocked = mine.any((p) => _states[p] == PermState.permanentlyDenied);
    final text = Theme.of(context).textTheme;
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: ok ? AppColors.ok : AppColors.warn),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(why, style: text.bodySmall),
                  if (!ok && !loading) ...[
                    const SizedBox(height: 4),
                    Text(ifDenied, style: text.bodySmall?.copyWith(color: AppColors.warn)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (loading)
              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            else if (ok)
              const Icon(Icons.check_circle, color: AppColors.ok)
            else
              TextButton(
                onPressed: () => _ask(perms),
                child: Text(blocked ? 'Settings' : 'Allow'),
              ),
          ],
        ),
      ),
    );
  }
}
