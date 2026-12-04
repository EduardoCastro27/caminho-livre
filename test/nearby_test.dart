import 'package:caminho_livre/models/community.dart';
import 'package:caminho_livre/models/indicator.dart';
import 'package:caminho_livre/services/geo.dart';
import 'package:caminho_livre/services/nearby_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const me = LatLng(-1.4554, -48.4902);
const _d = Distance();

CommunityReport report(String id, String type, double meters, double bearing) =>
    CommunityReport(
      id: id,
      type: ProblemType.byName(type),
      level: ProblemType.byName(type).defaultLevel,
      point: _d.offset(me, meters, bearing),
      address: '',
      description: id,
      status: 'confirmada',
    );

void main() {
  test('só entra o que está dentro do raio', () {
    final items = NearbyService.around(
      me: me,
      radius: 2000,
      reports: [
        report('perto', 'Buraco', 300, 0),
        report('longe', 'Buraco', 2600, 0),
      ],
      segments: const [],
    );
    expect(items.map((i) => i.title), ['perto']);
  });

  test('trecho conta pela parte mais próxima da linha', () {
    final segment = CommunitySegment(
      id: 's',
      points: [_d.offset(me, 2500, 270), _d.offset(me, 2500, 90)],
      level: IndicatorLevel.blocked,
      description: 'linha',
      status: 'publicada',
    );
    final items = NearbyService.around(
      me: me,
      radius: 2000,
      reports: const [],
      segments: [segment],
    );
    expect(items, hasLength(1));
    expect(items.first.distance, lessThan(5));
  });

  test('prioriza à frente e vermelho', () {
    final items = NearbyService.around(
      me: me,
      radius: 2000,
      heading: 0, // caminhando para o norte
      reports: [
        report('atrás laranja', 'Buraco', 200, 180),
        report('à frente laranja', 'Buraco', 300, 10),
        report('à frente vermelho', 'Degrau sem rampa', 400, 350),
      ],
      segments: const [],
    );
    expect(items.map((i) => i.title).toList(), [
      'à frente vermelho',
      'à frente laranja',
      'atrás laranja',
    ]);
    expect(items.first.ahead, isTrue);
    expect(items.last.ahead, isFalse);
  });

  test('direção vem do deslocamento quando a bússola não serve', () {
    final north = _d.offset(me, 10, 0);
    final h = NearbyService.heading(current: north, previous: me);
    expect(Geo.angleBetween(h!, 0), lessThan(1));
    expect(NearbyService.heading(current: me, previous: me), isNull);
  });

  test('rótulo do raio', () {
    expect(NearbyService.radiusLabel(500), '500 m');
    expect(NearbyService.radiusLabel(2000), '2 km');
  });
}
