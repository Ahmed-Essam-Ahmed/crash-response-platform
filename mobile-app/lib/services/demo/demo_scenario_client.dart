// DEMO MODE ONLY. Asks the hospital platform for one random seeded driver and
// one random point on an Egyptian road (GET /demo/scenario, website started
// with DEMO_MODE=on). The demo crash then dispatches as that driver, from
// that place — the phone's own profile, contacts and GPS are untouched.

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/domain.dart';

class DemoScenario {
  const DemoScenario({
    required this.driverCode,
    required this.driverName,
    required this.profile,
    required this.contacts,
    required this.location,
    required this.locationLabel,
  });

  final String driverCode;
  final String driverName;
  final MedicalProfile profile;
  final List<EmergencyContact> contacts;
  final GeoLocation location;
  final String locationLabel;
}

class DemoScenarioException implements Exception {
  const DemoScenarioException(this.message);
  final String message;

  @override
  String toString() => message;
}

class DemoScenarioClient {
  DemoScenarioClient({required String baseUrl, required this.ingestKey, http.Client? client})
      : _endpoint = Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/demo/scenario'),
        _client = client ?? http.Client();

  final Uri _endpoint;
  final String ingestKey;
  final http.Client _client;

  Future<DemoScenario> fetch() async {
    final http.Response res;
    try {
      res = await _client
          .get(_endpoint, headers: {'X-Ingest-Key': ingestKey})
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw DemoScenarioException(
          'Website not reachable at ${_endpoint.authority} — is it running and on the same Wi-Fi?');
    }
    if (res.statusCode == 404) {
      throw const DemoScenarioException('Demo mode is off on the website (start it with DEMO_MODE=on)');
    }
    if (res.statusCode != 200) {
      throw DemoScenarioException('Website answered HTTP ${res.statusCode}');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final d = body['driver'] as Map<String, dynamic>;
    final loc = body['location'] as Map<String, dynamic>;

    List<String> split(Object? v, String sep) {
      final s = (v as String? ?? '').trim();
      if (s.isEmpty || s.toLowerCase() == 'none known' || s.toLowerCase() == 'none') {
        return const [];
      }
      return [for (final p in s.split(sep)) if (p.trim().isNotEmpty) p.trim()];
    }

    final name = d['full_name'] as String? ?? '';
    final rawContacts = (body['contacts'] as List? ?? const []).cast<Map<String, dynamic>>();
    return DemoScenario(
      driverCode: d['code'] as String? ?? '',
      driverName: name,
      profile: MedicalProfile(
        fullName: name,
        age: (d['age'] as num?)?.toInt(),
        sex: d['gender'] as String?,
        bloodType: d['blood_type'] as String?,
        conditions: split(d['conditions'], ','),
        medications: split(d['medications'], ';'),
        allergies: split(d['allergies'], ','),
      ),
      contacts: [
        for (var i = 0; i < rawContacts.length; i++)
          EmergencyContact(
            id: 'demo-${i + 1}',
            name: rawContacts[i]['relation'] == null
                ? rawContacts[i]['full_name'] as String
                : '${rawContacts[i]['full_name']} (${rawContacts[i]['relation']})',
            phone: rawContacts[i]['phone'] as String? ?? '',
            priority: i + 1,
          ),
      ],
      location: GeoLocation(
        latitude: (loc['lat'] as num).toDouble(),
        longitude: (loc['lon'] as num).toDouble(),
        timestamp: DateTime.now(),
      ),
      locationLabel: loc['label'] as String? ?? '',
    );
  }
}
