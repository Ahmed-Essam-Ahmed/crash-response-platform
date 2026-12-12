import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:safedrive/services/demo/demo_scenario_client.dart';

const _body = {
  'driver': {
    'code': 'drv-007',
    'full_name': 'Mariam Adel',
    'age': 34,
    'gender': 'female',
    'blood_type': 'A+',
    'conditions': 'Asthma, Hypertension',
    'medications': 'Salbutamol inhaler as needed; Amlodipine 5 mg daily',
    'allergies': 'Penicillin',
  },
  'contacts': [
    {'full_name': 'Hoda Adel', 'relation': 'Mother', 'phone': '01000000000', 'is_primary': true},
    {'full_name': 'Karim Adel', 'relation': 'Brother', 'phone': '01000000000', 'is_primary': false},
  ],
  'location': {'lat': 30.0482, 'lon': 31.2322, 'label': 'Corniche El Nil, Cairo', 'governorate': 'Cairo'},
};

void main() {
  test('parses driver, contacts and road point from GET /demo/scenario', () async {
    late http.Request seen;
    final client = MockClient((req) async {
      seen = req;
      return http.Response(jsonEncode(_body), 200);
    });
    final s = await DemoScenarioClient(baseUrl: 'http://h:8000/', ingestKey: 'k', client: client).fetch();

    expect(seen.url.toString(), 'http://h:8000/demo/scenario');
    expect(seen.headers['X-Ingest-Key'], 'k');
    expect(s.driverCode, 'drv-007');
    expect(s.driverName, 'Mariam Adel');
    expect(s.profile.fullName, 'Mariam Adel');
    expect(s.profile.age, 34);
    expect(s.profile.sex, 'female');
    expect(s.profile.bloodType, 'A+');
    expect(s.profile.conditions, ['Asthma', 'Hypertension']);
    expect(s.profile.medications, ['Salbutamol inhaler as needed', 'Amlodipine 5 mg daily']);
    expect(s.profile.allergies, ['Penicillin']);
    expect(s.contacts.map((c) => c.name), ['Hoda Adel (Mother)', 'Karim Adel (Brother)']);
    expect(s.contacts.map((c) => c.priority), [1, 2]);
    expect(s.contacts.every((c) => c.phone == '01000000000'), isTrue);
    expect(s.location.latitude, 30.0482);
    expect(s.location.longitude, 31.2322);
    expect(s.locationLabel, 'Corniche El Nil, Cairo');
  });

  test('"None known" allergies and empty fields become empty lists', () async {
    final body = jsonDecode(jsonEncode(_body)) as Map<String, dynamic>;
    (body['driver'] as Map<String, dynamic>)
      ..['allergies'] = 'None known'
      ..['conditions'] = ''
      ..['medications'] = '';
    final client = MockClient((_) async => http.Response(jsonEncode(body), 200));
    final s = await DemoScenarioClient(baseUrl: 'http://h', ingestKey: 'k', client: client).fetch();
    expect(s.profile.allergies, isEmpty);
    expect(s.profile.conditions, isEmpty);
    expect(s.profile.medications, isEmpty);
  });

  test('demo mode off on the website (404) is a clear error', () async {
    final client = MockClient((_) async => http.Response('{"detail":"Not Found"}', 404));
    expect(
      DemoScenarioClient(baseUrl: 'http://h', ingestKey: 'k', client: client).fetch(),
      throwsA(isA<DemoScenarioException>()),
    );
  });

  test('an unreachable website gives a short message naming the address', () async {
    final client = MockClient((_) async => throw const SocketException('no route'));
    await expectLater(
      DemoScenarioClient(baseUrl: 'http://172.20.10.2:8000', ingestKey: 'k', client: client).fetch(),
      throwsA(isA<DemoScenarioException>().having((e) => e.message, 'message',
          'Website not reachable at 172.20.10.2:8000 — is it running and on the same Wi-Fi?')),
    );
  });
}
