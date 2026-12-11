import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:via_livre/screens/active_navigation_screen.dart';
import 'package:via_livre/services/geo.dart';
import 'package:via_livre/services/route_service.dart';
import 'package:via_livre/services/sidewalk_geometry.dart';
import 'package:via_livre/services/street_data.dart';
import 'package:via_livre/state/app_state.dart';
import 'package:via_livre/theme/app_theme.dart';

const lat0 = -1.4558;
const lng0 = -48.4902;

/// Ponto a [east] metros a leste e [north] metros ao norte da origem.
LatLng at(double east, double north) => LatLng(
  lat0 + north / 110540,
  lng0 + east / (111320 * math.cos(lat0 * math.pi / 180)),
);

/// Metros ao norte da origem.
double northOf(LatLng p) => (p.latitude - lat0) * 110540;

/// Rua reta de oeste para leste, com 200 m.
final road = OsmWay(
  id: 1,
  kind: WayKind.road,
  points: [at(0, 0), at(100, 0), at(200, 0)],
  halfWidth: 4,
);

/// Trecho gravado caminhando na calçada norte, com zigue-zague do GPS.
final recorded = [
  for (var i = 0; i <= 30; i++) at(20 + i * 5, 6 + (i.isEven ? 2.5 : -2.5)),
];

void main() {
  group('trecho na calçada', () {
    test('suavizar tira o zigue-zague do GPS', () {
      double zigzag(List<LatLng> pts) {
        var sum = 0.0;
        for (var i = 1; i < pts.length; i++) {
          sum += (northOf(pts[i]) - northOf(pts[i - 1])).abs();
        }
        return sum;
      }

      final smooth = SidewalkGeometry.clean(recorded);
      expect(zigzag(smooth), lessThan(zigzag(recorded) / 3));
      expect(smooth.first, recorded.first);
      expect(smooth.last, recorded.last);
    });

    test('simplificar mantém as pontas e tira pontos alinhados', () {
      final straight = [for (var i = 0; i <= 20; i++) at(i * 5, 0)];
      final out = SidewalkGeometry.simplify(straight, 1);
      expect(out, [straight.first, straight.last]);
    });

    test('paralela fica do lado pedido', () {
      final left = SidewalkGeometry.offset(road.points, 5);
      final right = SidewalkGeometry.offset(road.points, -5);
      for (final p in left) {
        expect(northOf(p), closeTo(5, .2));
      }
      for (final p in right) {
        expect(northOf(p), closeTo(-5, .2));
      }
    });

    test('distância com sinal: esquerda positiva, direita negativa', () {
      expect(
        SidewalkGeometry.signedDistance(at(50, 7), road.points),
        closeTo(7, .3),
      );
      expect(
        SidewalkGeometry.signedDistance(at(50, -7), road.points),
        closeTo(-7, .3),
      );
    });

    test('sem calçada mapeada, vai para o lado da rua onde a pessoa andou', () {
      final placed = SidewalkGeometry.place(recorded, [road]);
      // Meio-fio a 4 m do eixo + 1,5 m até o meio da calçada.
      for (final p in placed) {
        expect(northOf(p), closeTo(5.5, .6));
      }
      // Do outro lado da rua, o trecho vai para o lado sul.
      final south = [
        for (final p in recorded) LatLng(2 * lat0 - p.latitude, p.longitude),
      ];
      for (final p in SidewalkGeometry.place(south, [road])) {
        expect(northOf(p), closeTo(-5.5, .6));
      }
    });

    test('com calçada mapeada, encaixa em cima dela', () {
      final sidewalk = OsmWay(
        id: 2,
        kind: WayKind.walkway,
        points: [at(0, 7), at(200, 7)],
      );
      final placed = SidewalkGeometry.place(recorded, [road, sidewalk]);
      for (final p in placed) {
        expect(northOf(p), closeTo(7, .4));
      }
    });

    test('longe de qualquer rua, só suaviza', () {
      final far = [
        for (final p in recorded) LatLng(p.latitude + .01, p.longitude),
      ];
      final placed = SidewalkGeometry.place(far, [road]);
      expect(placed, SidewalkGeometry.clean(far));
    });

    test('largura da rua vem das etiquetas do OpenStreetMap', () {
      expect(OsmWay.halfWidthOf({'width': '10'}), 5);
      expect(OsmWay.halfWidthOf({'lanes': '4'}), closeTo(6.4, .01));
      expect(OsmWay.halfWidthOf({'highway': 'primary'}), 7);
      expect(OsmWay.halfWidthOf({'highway': 'residential'}), 4);
    });
  });

  group('dados do OpenStreetMap', () {
    final json = {
      'elements': [
        {
          'type': 'way',
          'id': 10,
          'tags': {'highway': 'residential', 'lanes': '2'},
          'geometry': [
            {'lat': lat0, 'lon': lng0},
            {'lat': lat0, 'lon': lng0 + .001},
          ],
        },
        {
          'type': 'way',
          'id': 11,
          'tags': {'highway': 'footway', 'footway': 'sidewalk'},
          'geometry': [
            {'lat': lat0 + .00006, 'lon': lng0},
            {'lat': lat0 + .00006, 'lon': lng0 + .001},
          ],
        },
        {
          'type': 'way',
          'id': 12,
          'tags': {'highway': 'footway', 'footway': 'crossing'},
          'geometry': [
            {'lat': lat0 - .0001, 'lon': lng0 + .0005},
            {'lat': lat0 + .0001, 'lon': lng0 + .0005},
          ],
        },
        // A mesma faixa também como ponto: não pode aparecer duas vezes.
        {
          'type': 'node',
          'id': 13,
          'lat': lat0,
          'lon': lng0 + .0005,
          'tags': {'highway': 'crossing'},
        },
      ],
    };

    test('separa ruas, calçadas e faixas de pedestres', () {
      final cell = StreetCell.parse(json);
      expect(cell.ways.where((w) => w.kind == WayKind.road), hasLength(1));
      expect(cell.ways.where((w) => w.kind == WayKind.walkway), hasLength(1));
      expect(cell.crossings, hasLength(1));
    });

    test('faixas perto da rota', () {
      final data = StreetData();
      final cell = StreetCell.parse(json);
      data.put(StreetData.keyOf(cell.crossings.first), cell);
      final route = [LatLng(lat0, lng0), LatLng(lat0, lng0 + .001)];
      expect(data.crossingsAlong(route), hasLength(1));
      final far = [LatLng(lat0 + .01, lng0), LatLng(lat0 + .01, lng0 + .001)];
      expect(data.crossingsAlong(far), isEmpty);
    });

    test('trecho com a área carregada vai para a calçada', () {
      final data = StreetData();
      // O trecho cruza a divisa entre duas áreas: precisa das duas.
      for (final key in StreetData.keysOf(recorded)) {
        data.put(key, StreetCell(ways: [road], crossings: const []));
      }
      for (final p in data.placed('s1', recorded)) {
        expect(northOf(p), closeTo(5.5, .6));
      }
    });
  });

  group('navegação', () {
    AccessibleRoute route() {
      final pts = [at(0, 0), at(150, 0), at(150, 120)];
      final cum = Geo.cumulative(pts);
      return RouteService.classify(
        points: pts,
        distance: cum.last,
        steps: [
          RouteService.describeManeuver(
            type: 'depart',
            modifier: null,
            street: 'Av. Pedro Miranda',
            along: 0,
            distance: 150,
          ),
          RouteService.describeManeuver(
            type: 'turn',
            modifier: 'left',
            street: 'Rua Curuçá',
            along: 150,
            distance: 120,
          ),
        ],
        reports: const [],
        segments: const [],
        profile: AppState.instance.profile,
      );
    }

    testWidgets('faixa com a manobra, resumo e orientação do mapa', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await AppState.instance.load();
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ActiveNavigationScreen(
            route: route(),
            destinationName: 'Mercado',
          ),
        ),
      );
      await tester.pump();

      // Próxima manobra no topo, com distância e rua.
      expect(find.text('150 m'), findsOneWidget);
      expect(find.text('Vire à esquerda na Rua Curuçá'), findsOneWidget);
      // Resumo embaixo: tempo, distância e chegada.
      expect(find.textContaining('chegada'), findsOneWidget);

      // SOS fixo, sempre à vista durante a navegação.
      expect(find.text('SOS'), findsOneWidget);

      // Orientação do mapa: começa girando com a direção.
      expect(AppState.instance.navHeadingUp, isTrue);
      await tester.tap(find.text('Direção'));
      await tester.pump();
      expect(AppState.instance.navHeadingUp, isFalse);
      expect(find.text('Norte'), findsOneWidget);

      // Mais opções: voz, vibração, rota alternativa e demonstração.
      await tester.tap(find.byTooltip('Mais opções'));
      await tester.pump();
      expect(find.text('Modo demonstração: simular caminhada'), findsOneWidget);
      expect(find.text('Buscar rota alternativa'), findsOneWidget);

      // Fecha a tela para encerrar timers e GPS.
      await tester.tap(find.byTooltip('Encerrar navegação'));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('texto ampliado e tema escuro cabem na tela', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await AppState.instance.load();
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: ActiveNavigationScreen(
            route: route(),
            destinationName: 'Mercado',
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Mais opções'));
      await tester.pump();
      // O painel rola em vez de estourar a tela.
      expect(tester.takeException(), isNull);
      expect(
        find.bySemanticsLabel(RegExp('Em 150 metros: Vire à esquerda')),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Encerrar navegação'));
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
