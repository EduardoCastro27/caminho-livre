import 'package:latlong2/latlong.dart';

import '../models/community.dart';
import '../models/indicator.dart';
import 'geo.dart';

/// Um registro da comunidade visto a partir da posição da pessoa.
class NearbyItem {
  const NearbyItem({
    required this.record,
    required this.level,
    required this.type,
    required this.kind,
    required this.title,
    required this.address,
    required this.closest,
    required this.distance,
    required this.ahead,
  });

  final CommunityRecord record;
  final IndicatorLevel level;
  final ProblemType type;

  /// "Ponto" ou "Trecho".
  final String kind;
  final String title;
  final String address;

  /// Ponto do registro mais próximo da pessoa.
  final LatLng closest;
  final double distance;

  /// Está na direção em que a pessoa caminha.
  final bool ahead;

  String get key => '${record.collection}/${record.id}';

  bool get isHazard => level != IndicatorLevel.safe;

  /// Menor = mais importante: perto, à frente e vermelho primeiro.
  double get priority {
    var score = distance;
    if (!ahead) score *= 2.5;
    if (level == IndicatorLevel.blocked) score *= .6;
    if (record.possiblyOutdated) score *= 1.5;
    return score;
  }
}

/// Filtra e ordena o que está ao redor da pessoa, dentro do raio escolhido.
class NearbyService {
  NearbyService._();

  /// Raio padrão de cobertura do mapa e dos alertas.
  static const defaultRadius = 500.0;

  /// Opções oferecidas nas configurações.
  static const radiusOptions = <double>[250, 500, 750, 1000];

  /// Maior raio do mapa; também é o raio fixo da busca de guias.
  static const maxRadius = 1000.0;

  /// Ajusta um raio salvo (de versões antigas, por exemplo 2 km) para a
  /// opção mais próxima.
  static double snapRadius(double meters) => radiusOptions.reduce(
    (a, b) => (a - meters).abs() <= (b - meters).abs() ? a : b,
  );

  /// Abertura (graus, para cada lado) considerada "à frente".
  static const aheadAngle = 60.0;

  static String radiusLabel(double meters) => meters < 1000
      ? '${meters.round()} m'
      : '${(meters / 1000).toStringAsFixed(meters % 1000 == 0 ? 0 : 1).replaceAll('.', ',')} km';

  /// Registros dentro de [radius] metros de [me], do mais ao menos
  /// importante. Sem [heading] conhecido, nada é considerado "à frente".
  static List<NearbyItem> around({
    required LatLng me,
    required double radius,
    required List<CommunityReport> reports,
    required List<CommunitySegment> segments,
    double? heading,
  }) {
    bool isAhead(LatLng target, double distance) {
      if (heading == null || distance < 5) return false;
      return Geo.angleBetween(Geo.bearing(me, target), heading) <= aheadAngle;
    }

    final items = <NearbyItem>[];
    for (final r in reports) {
      final d = Geo.meters(me, r.point);
      if (d > radius) continue;
      items.add(
        NearbyItem(
          record: r,
          level: r.effectiveLevel,
          type: r.type,
          kind: 'Ponto',
          title: r.reason,
          address: r.address,
          closest: r.point,
          distance: d,
          ahead: isAhead(r.point, d),
        ),
      );
    }
    for (final s in segments) {
      final level = s.level;
      if (level == null) continue;
      final closest = Geo.nearestOn(me, s.points);
      final d = Geo.meters(me, closest);
      if (d > radius) continue;
      items.add(
        NearbyItem(
          record: s,
          level: level,
          type: s.type,
          kind: 'Trecho',
          title: s.reason,
          address: s.address,
          closest: closest,
          distance: d,
          ahead: isAhead(closest, d),
        ),
      );
    }
    items.sort((a, b) => a.priority.compareTo(b.priority));
    return items;
  }

  /// Direção do deslocamento: usa a bússola do GPS quando a pessoa está
  /// andando; senão, o rumo entre as duas últimas posições.
  static double? heading({
    required LatLng current,
    LatLng? previous,
    double? gpsHeading,
    double? speed,
  }) {
    if (gpsHeading != null &&
        gpsHeading >= 0 &&
        (speed ?? 0) > .4 &&
        !(gpsHeading == 0 && (speed ?? 0) == 0)) {
      return gpsHeading;
    }
    if (previous != null && Geo.meters(previous, current) >= 4) {
      return Geo.bearing(previous, current);
    }
    return null;
  }
}
