import 'dart:math' as math;

import 'package:caminho_livre/models/community.dart';
import 'package:caminho_livre/models/indicator.dart';
import 'package:caminho_livre/services/city_report.dart';
import 'package:caminho_livre/services/duplicate_service.dart';
import 'package:caminho_livre/services/geohash.dart';
import 'package:caminho_livre/widgets/contribution.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _d = Distance();
const belem = LatLng(-1.4554, -48.4902);

CommunityReport report(
  String id,
  String type,
  LatLng p, {
  IndicatorLevel? level,
  int confirms = 0,
  String status = 'publicada',
  DateTime? created,
}) => CommunityReport(
  id: id,
  type: ProblemType.byName(type),
  level: level ?? ProblemType.byName(type).defaultLevel,
  point: p,
  address: 'Rua $id',
  description: id,
  status: status,
  freshness: Freshness(createdAt: created, confirmCount: confirms),
);

void main() {
  group('geohash', () {
    test('codifica como o padrão de referência', () {
      expect(
        Geohash.encode(const LatLng(57.64911, 10.40744), 11),
        'u4pruydqqvj',
      );
    });

    test('as faixas cobrem pontos dentro do raio', () {
      final bounds = Geohash.queryBounds(belem, 6000);
      expect(bounds.length, lessThanOrEqualTo(9));
      final rnd = math.Random(7);
      for (var i = 0; i < 200; i++) {
        final p = _d.offset(
          belem,
          rnd.nextDouble() * 6000,
          rnd.nextDouble() * 360,
        );
        final h = Geohash.encode(p);
        expect(
          bounds.any((b) => h.compareTo(b.$1) >= 0 && h.compareTo(b.$2) < 0),
          isTrue,
          reason: '$p ($h) ficou fora',
        );
      }
    });
  });

  group('duplicados', () {
    test('ponto a menos de 25 m é o mesmo lugar', () {
      final existing = report('a', 'Buraco', _d.offset(belem, 10, 90));
      final far = report('b', 'Buraco', _d.offset(belem, 60, 90));
      final gone = report(
        'c',
        'Buraco',
        _d.offset(belem, 5, 0),
        status: 'resolvida',
      );
      final found = Duplicates.forPoint(belem, [existing, far, gone], const []);
      expect(found.map((i) => i.record.id), ['a']);
    });

    test('trecho gravado por cima de um existente', () {
      final old = CommunitySegment(
        id: 's',
        points: [belem, _d.offset(belem, 200, 0)],
        level: IndicatorLevel.caution,
        description: '',
        status: 'publicada',
      );
      final same = [
        _d.offset(belem, 8, 90),
        _d.offset(_d.offset(belem, 100, 0), 8, 90),
        _d.offset(_d.offset(belem, 190, 0), 8, 90),
      ];
      final other = [_d.offset(belem, 300, 90), _d.offset(belem, 500, 90)];
      expect(Duplicates.forLine(same, [old]), hasLength(1));
      expect(Duplicates.forLine(other, [old]), isEmpty);
    });
  });

  group('contagem de votos', () {
    test('voto novo soma, repetir não muda, trocar move', () {
      expect(voteCounterChanges(previous: null, next: 'confirmar').keys, [
        'confirmCount',
      ]);
      expect(
        voteCounterChanges(previous: 'confirmar', next: 'confirmar'),
        isEmpty,
      );
      final swap = voteCounterChanges(previous: 'confirmar', next: 'contestar');
      expect(swap.keys.toSet(), {'confirmCount', 'contestCount'});
      expect(swap['contestCount'], FieldValue.increment(1));
      expect(swap['confirmCount'], FieldValue.increment(-1));
    });
  });

  group('relatório para a prefeitura', () {
    final now = DateTime(2026, 12, 4);
    final rows = CityReport.rows(
      [
        report('laranja muito confirmado', 'Buraco', belem, confirms: 9),
        report(
          'vermelho',
          'Degrau sem rampa',
          belem,
          level: IndicatorLevel.blocked,
          confirms: 1,
          created: DateTime(2026, 11, 4),
        ),
        report('resolvido', 'Degrau sem rampa', belem, status: 'resolvida'),
        report('ok', 'Buraco', belem, level: IndicatorLevel.safe),
      ],
      const [],
      now: now,
    );

    test('vermelhos primeiro, sem resolvidos nem verdes', () {
      expect(rows.map((r) => r.address), [
        'Rua vermelho',
        'Rua laranja muito confirmado',
      ]);
      expect(rows.first.openDays, 30);
    });

    test('CSV com cabeçalho e uma linha por problema', () {
      final lines = CityReport.csv(rows).split('\n');
      expect(lines, hasLength(3));
      expect(lines.first, startsWith('Nível;Tipo;Problema'));
      expect(lines[1], startsWith('Bloqueado;Ponto;'));
    });
  });
}
