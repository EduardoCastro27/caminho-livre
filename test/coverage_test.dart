import 'package:caminho_livre/services/guide_service.dart';
import 'package:caminho_livre/services/nearby_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// Ponto a [meters] ao norte de [from] (1 grau de latitude ≈ 110,6 km).
LatLng north(LatLng from, double meters) =>
    LatLng(from.latitude + meters / 110574, from.longitude);

GuideInfo guide(
  String id, {
  LatLng? base,
  int radius = 1000,
  bool active = true,
  bool verified = true,
}) => GuideInfo.fromMap(id, {
  'name': id,
  'active': active,
  'verified': verified,
  'serviceRadius': radius,
  if (base != null) 'base': GeoPoint(base.latitude, base.longitude),
});

void main() {
  const me = LatLng(-1.4558, -48.4902);

  group('Raios do mapa', () {
    test('quatro opções, 500 m como padrão', () {
      expect(NearbyService.radiusOptions, [250, 500, 750, 1000]);
      expect(NearbyService.defaultRadius, 500);
      expect(NearbyService.maxRadius, 1000);
    });

    test('raio salvo de versões antigas vai para a opção mais próxima', () {
      expect(NearbyService.snapRadius(2000), 1000);
      expect(NearbyService.snapRadius(5000), 1000);
      expect(NearbyService.snapRadius(500), 500);
      expect(NearbyService.snapRadius(300), 250);
      expect(NearbyService.snapRadius(700), 750);
    });

    test('rótulos', () {
      expect(NearbyService.radiusLabel(250), '250 m');
      expect(NearbyService.radiusLabel(1000), '1 km');
    });
  });

  group('Busca de guias', () {
    test('sempre 1 km a partir de quem pede, mais perto primeiro', () {
      final list = rankGuides(
        guides: [
          guide('longe', base: north(me, 900)),
          guide('perto', base: north(me, 200)),
          guide('fora', base: north(me, 1500)),
          guide('sem-ponto'),
          guide('inativo', base: north(me, 100), active: false),
          guide('sem-selo', base: north(me, 150), verified: false),
        ],
        preferredIds: const {},
        me: me,
      );
      expect(list.map((m) => m.guide.id), ['perto', 'longe']);
      expect(list.first.distance, closeTo(200, 5));
    });

    test('respeita o raio de atendimento de cada guia', () {
      final list = rankGuides(
        guides: [
          guide('curto', base: north(me, 600), radius: 500),
          guide('amplo', base: north(me, 600), radius: 750),
        ],
        preferredIds: const {},
        me: me,
      );
      expect(list.map((m) => m.guide.id), ['amplo']);
    });

    test('guias de preferência vêm primeiro, a qualquer distância', () {
      final list = rankGuides(
        guides: [
          guide('vizinho', base: north(me, 100)),
          guide('preferido', base: north(me, 8000), radius: 250),
          guide('preferido-sem-ponto'),
        ],
        preferredIds: const {'preferido', 'preferido-sem-ponto'},
        me: me,
      );
      expect(list.map((m) => m.guide.id), [
        'preferido',
        'preferido-sem-ponto',
        'vizinho',
      ]);
      expect(list.first.preferred, isTrue);
    });

    test('sem localização, só os de preferência; nunca a própria pessoa', () {
      final list = rankGuides(
        guides: [
          guide('perto', base: north(me, 100)),
          guide('preferido'),
          guide('eu', base: north(me, 50)),
        ],
        preferredIds: const {'preferido', 'eu'},
        me: null,
        myUid: 'eu',
      );
      expect(list.map((m) => m.guide.id), ['preferido']);
    });
  });

  group('Distância e tempo para o guia', () {
    test('distância aproximada, sem falsa precisão', () {
      expect(distanceLabel(420), '~400 m');
      expect(distanceLabel(12), '~50 m');
      expect(distanceLabel(2340), '~2,3 km');
    });

    test('tempo estimado a pé', () {
      expect(walkMinutes(10), 1);
      expect(walkMinutes(750), 10);
      expect(distanceAndEta(2340), '~2,3 km • cerca de 32 min a pé');
    });

    test('ponto do guia é arredondado (cerca de 100 m)', () {
      final p = roundedBase(const LatLng(-1.45583, -48.49027));
      expect(p.latitude, -1.456);
      expect(p.longitude, -48.490);
    });

    test('perfil do guia lê ponto e raio; raio fica entre 250 m e 1 km', () {
      final g = GuideInfo.fromMap('g', {
        'base': const GeoPoint(-1.4, -48.4),
        'serviceRadius': 5000,
      });
      expect(g.base, const LatLng(-1.4, -48.4));
      expect(g.serviceRadius, 1000);
      expect(GuideInfo.fromMap('h', {}).serviceRadius, 1000);
    });

    test('pedido traz só a distância aproximada', () {
      final r = GuideRequest.fromMap('r', {
        'status': 'pendente',
        'approxDistance': 2350,
      });
      expect(r.approxDistance, 2350);
      expect(r.requesterLocation, isNull);
    });

    test('vínculo tem um id por par guia/pessoa', () {
      expect(GuideLink.idFor('guia', 'pessoa'), 'guia_pessoa');
    });
  });
}
