import 'package:caminho_livre/models/community.dart';
import 'package:caminho_livre/models/indicator.dart';
import 'package:caminho_livre/models/user_profile.dart';
import 'package:caminho_livre/services/geo.dart';
import 'package:caminho_livre/services/route_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// Rota reta de ~550 m para leste em Belém.
final line = [
  for (var i = 0; i <= 10; i++) LatLng(-1.4558, -48.4902 + i * 0.0005),
];

CommunityReport report(
  String id,
  String category,
  LatLng point, {
  IndicatorLevel? level,
  String status = 'confirmada',
}) {
  final type = ProblemType.byName(category);
  return CommunityReport(
    id: id,
    type: type,
    level: level ?? type.defaultLevel,
    point: point,
    address: 'Rua Teste',
    description: '',
    status: status,
  );
}

AccessibleRoute classify(
  List<CommunityReport> reports, {
  UserProfile profile = const UserProfile(),
  List<CommunitySegment> segments = const [],
}) {
  final cum = Geo.cumulative(line);
  return RouteService.classify(
    points: line,
    distance: cum.last,
    steps: [
      RouteService.describeManeuver(
        type: 'depart',
        modifier: null,
        street: 'Av. Pedro Miranda',
        along: 0,
        distance: cum.last,
      ),
    ],
    reports: reports,
    segments: segments,
    profile: profile,
  );
}

void main() {
  test('rota sem registros fica toda regular', () {
    final route = classify(const []);
    expect(route.hazards, isEmpty);
    expect(route.overall, IndicatorLevel.safe);
    expect(route.pieces.single.level, IndicatorLevel.safe);
    expect(route.safeShare, 1);
  });

  test('obstáculo perto da linha vira alerta na posição certa', () {
    final onRoute = LatLng(line[4].latitude + 0.00005, line[4].longitude);
    final far = LatLng(line[4].latitude + 0.01, line[4].longitude);
    final route = classify([
      report('a', 'Obra', onRoute),
      report('b', 'Obra', far),
    ]);
    expect(route.hazards, hasLength(1));
    final hazard = route.hazards.single;
    expect(hazard.level, IndicatorLevel.blocked);
    final expected = Geo.cumulative(line)[4];
    expect((hazard.start + hazard.end) / 2, closeTo(expected, 15));
    expect(route.overall, IndicatorLevel.blocked);
    expect(route.pieces.map((p) => p.level), contains(IndicatorLevel.blocked));
    expect(hazard.spokenAlert(150), startsWith('Em 150 metros'));
  });

  test('perfil cadeirante eleva calçada estreita para bloqueio', () {
    final point = line[6];
    const wheelchair = UserProfile(
      conditions: ['Cadeirante'],
      difficulty: Difficulty.moderate,
    );
    final standard = classify([report('c', 'Calçada estreita', point)]);
    final adapted = classify([
      report('c', 'Calçada estreita', point),
    ], profile: wheelchair);
    expect(standard.hazards.single.level, IndicatorLevel.caution);
    expect(adapted.hazards.single.level, IndicatorLevel.blocked);
    expect(adapted.hazards.single.personalNote, isNotNull);
  });

  test('ocorrência resolvida não gera alerta', () {
    final route = classify([
      report('d', 'Buraco', line[2], status: 'resolvida'),
    ]);
    expect(route.hazards, isEmpty);
  });

  test('ranking prefere a rota sem bloqueios', () {
    final blocked = classify([report('e', 'Degrau', line[5])]);
    final clear = classify(const []);
    final ranked = RouteService.rank([blocked, clear], const UserProfile());
    expect(ranked.first, same(clear));
    expect(ranked.first.isRecommended, isTrue);
  });

  test('trecho gravado pela comunidade cobre a extensão correspondente', () {
    final segment = CommunitySegment(
      id: 's',
      points: line.sublist(2, 5),
      level: IndicatorLevel.caution,
      description: 'Piso irregular',
      status: 'confirmada',
    );
    final route = classify(const [], segments: [segment]);
    final hazard = route.hazards.single;
    final cum = Geo.cumulative(line);
    expect(hazard.start, closeTo(cum[2], 1));
    expect(hazard.end, closeTo(cum[4], 1));
    expect(hazard.reason, 'Piso irregular');
  });

  test('manobras do OSRM viram instruções em português', () {
    final step = RouteService.describeManeuver(
      type: 'turn',
      modifier: 'right',
      street: 'Rua Bela Cintra',
      along: 0,
      distance: 10,
    );
    expect(step.instruction, 'Vire à direita na Rua Bela Cintra');
    final arrive = RouteService.describeManeuver(
      type: 'arrive',
      modifier: null,
      street: '',
      along: 0,
      distance: 0,
    );
    expect(arrive.instruction, 'Você chegou ao destino');
  });
}
