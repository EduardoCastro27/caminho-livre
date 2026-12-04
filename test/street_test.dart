import 'dart:convert';

import 'package:caminho_livre/models/community.dart';
import 'package:caminho_livre/models/indicator.dart';
import 'package:caminho_livre/models/user_profile.dart';
import 'package:caminho_livre/services/geo.dart';
import 'package:caminho_livre/services/outbox.dart';
import 'package:caminho_livre/services/route_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

const _d = Distance();
const from = LatLng(-1.4554, -48.4902);
final to = _d.offset(from, 400, 0); // 400 m ao norte

/// Resposta OSRM mínima com uma rota pela [line].
String osrm(List<LatLng> line, {int legs = 1}) {
  final dist = Geo.cumulative(line).last;
  Map<String, dynamic> step(String type, double d) => {
    'distance': d,
    'name': 'Rua Teste',
    'maneuver': {'type': type},
  };
  return jsonEncode({
    'code': 'Ok',
    'routes': [
      {
        'distance': dist,
        'duration': dist / 1.2,
        'geometry': {
          'coordinates': [
            for (final p in line) [p.longitude, p.latitude],
          ],
        },
        'legs': [
          for (var l = 0; l < legs; l++)
            {
              'steps': [step('depart', dist / legs), step('arrive', 0)],
            },
        ],
      },
    ],
  });
}

void main() {
  group('desvio de trecho bloqueado', () {
    test('pontos de passagem ficam dos dois lados da linha', () {
      final line = [from, to];
      final vias = RouteService.detourVias(line, Geo.cumulative(line), 200);
      expect(vias, hasLength(4));
      final middle = _d.offset(from, 200, 0);
      for (final v in vias) {
        final m = Geo.meters(middle, v);
        expect(m, anyOf(closeTo(80, 2), closeTo(160, 2)));
      }
      // Dois a leste e dois a oeste.
      expect(vias.where((v) => v.longitude > from.longitude), hasLength(2));
      expect(vias.where((v) => v.longitude < from.longitude), hasLength(2));
    });

    test('quando a rota direta está bloqueada, recomenda o desvio', () async {
      final blocked = CommunityReport(
        id: 'b',
        type: ProblemType.byName('Degrau sem rampa'),
        level: IndicatorLevel.blocked,
        point: _d.offset(from, 200, 0),
        address: 'Rua Teste',
        description: 'degrau',
        status: 'confirmada',
      );
      final side = _d.offset(_d.offset(from, 200, 0), 120, 90);
      final detourLine = [from, _d.offset(from, 120, 90), side, to];
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        final waypoints = req.url.pathSegments.last.split(';').length;
        return http.Response(
          waypoints == 2 ? osrm([from, to]) : osrm(detourLine, legs: 2),
          200,
        );
      });
      final routes = await RouteService(client: client).plan(
        from: from,
        to: to,
        reports: [blocked],
        segments: const [],
        profile: const UserProfile(),
      );
      expect(calls, 5); // rota direta + 4 tentativas de desvio
      expect(routes.first.isDetour, isTrue);
      expect(routes.first.isRecommended, isTrue);
      expect(routes.first.blockedCount, 0);
      expect(routes.length, lessThanOrEqualTo(3));
      // O ponto de passagem não vira "Você chegou" no meio do caminho.
      expect(
        routes.first.steps.where((s) => s.instruction.contains('chegou')),
        hasLength(1),
      );
    });

    test('sem bloqueio, não pede desvios', () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response(osrm([from, to]), 200);
      });
      final routes = await RouteService(client: client).plan(
        from: from,
        to: to,
        reports: const [],
        segments: const [],
        profile: const UserProfile(),
      );
      expect(calls, 1);
      expect(routes.single.isDetour, isFalse);
    });
  });

  group('fila offline', () {
    final record = PendingRecord(
      id: 'abc',
      collection: 'segments',
      savedAt: DateTime(2026, 12, 4),
      photo: base64Encode([1, 2, 3]),
      data: {
        'description': 'calçada quebrada',
        'points': [
          [-1.45, -48.49],
          [-1.46, -48.48],
        ],
      },
    );

    test('sobrevive a ida e volta em JSON', () {
      final back = PendingRecord.fromJson(
        jsonDecode(jsonEncode(record.toJson())),
      )!;
      expect(back.id, 'abc');
      expect(back.isSegment, isTrue);
      expect(back.photo, record.photo);
      expect(back.data['points'], record.data['points']);
    });

    test('converte pontos para GeoPoint na hora de enviar', () {
      final data = record.firestoreData();
      final points = data['points'] as List<GeoPoint>;
      expect(points.first.latitude, -1.45);
      expect(points.last.longitude, -48.48);
      expect(data['description'], 'calçada quebrada');
      expect(data.containsKey('createdAt'), isTrue);
    });

    test('ignora item corrompido', () {
      expect(PendingRecord.fromJson({'id': 1}), isNull);
      expect(PendingRecord.fromJson('x'), isNull);
    });
  });
}
