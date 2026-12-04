import 'package:caminho_livre/models/community.dart';
import 'package:caminho_livre/models/indicator.dart';
import 'package:caminho_livre/services/validation_queue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _d = Distance();
const base = LatLng(-1.4554, -48.4902);

CommunityReport point(
  String id,
  LatLng p, {
  int confirms = 0,
  String status = 'publicada',
  String type = 'Buraco',
  DateTime? created,
}) => CommunityReport(
  id: id,
  type: ProblemType.byName(type),
  level: ProblemType.byName(type).defaultLevel,
  point: p,
  address: '',
  description: id,
  status: status,
  freshness: Freshness(confirmCount: confirms, createdAt: created),
);

CommunitySegment line(String id, double offsetEast, {int confirms = 0}) =>
    CommunitySegment(
      id: id,
      points: [
        _d.offset(_d.offset(base, 500, 0), offsetEast, 90),
        _d.offset(_d.offset(base, 700, 0), offsetEast, 90),
      ],
      level: IndicatorLevel.blocked,
      description: id,
      status: 'publicada',
      freshness: Freshness(confirmCount: confirms),
    );

void main() {
  test('envios do mesmo lugar viram um grupo, o mais confirmado na frente', () {
    final groups = ValidationQueue.build([
      point('a', base, confirms: 1),
      point('b', _d.offset(base, 10, 90), confirms: 3),
      point('c', _d.offset(base, 20, 90)), // liga em b, a 20 m de a
      point('longe', _d.offset(base, 300, 0)),
    ], const []);
    expect(groups, hasLength(2));
    final first = groups.first;
    expect(first.primary.id, 'b');
    expect(first.similar.map((r) => r.id), unorderedEquals(['a', 'c']));
    expect(first.submissions, 3);
    expect(first.confirmations, 4);
    expect(first.support, 7);
    // a (1 + envio) e c (0 + envio) passam para o principal.
    expect(first.mergedConfirmations, 3);
  });

  test('trechos sobrepostos se juntam; validados e resolvidos ficam fora', () {
    final groups = ValidationQueue.build(
      [point('ok', base, status: 'confirmada')],
      [line('s1', 0), line('s2', 6, confirms: 2), line('outro', 200)],
    );
    expect(groups, hasLength(2));
    expect(groups.first.primary.id, 's2');
    expect(groups.first.similar.single.id, 's1');
    expect(groups.first.level, IndicatorLevel.blocked);
  });

  test('sem apoio extra, o mais grave vem primeiro', () {
    final groups = ValidationQueue.build([
      point('laranja', base),
      point('vermelho', _d.offset(base, 500, 0), type: 'Degrau sem rampa'),
    ], const []);
    expect(groups.first.primary.id, 'vermelho');
  });
}
