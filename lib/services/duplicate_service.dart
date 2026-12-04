import 'package:latlong2/latlong.dart';

import '../models/community.dart';
import 'geo.dart';
import 'nearby_service.dart';

/// Encontra registros que provavelmente são o mesmo problema que a pessoa
/// está para registrar, para ela confirmar o existente em vez de duplicar.
class Duplicates {
  Duplicates._();

  /// Um ponto novo a até esta distância de um registro é o mesmo lugar.
  static const pointRadius = 25.0;

  /// Distância máxima entre o trecho gravado e um trecho existente.
  static const lineTolerance = 20.0;

  /// Parte do trecho novo que precisa coincidir com o existente.
  static const lineOverlap = 0.6;

  static List<NearbyItem> forPoint(
    LatLng point,
    List<CommunityReport> reports,
    List<CommunitySegment> segments,
  ) => NearbyService.around(
    me: point,
    radius: pointRadius,
    reports: reports,
    segments: segments,
  ).where((i) => !i.record.resolved).take(3).toList();

  static List<NearbyItem> forLine(
    List<LatLng> line,
    List<CommunitySegment> segments,
  ) {
    if (line.length < 2) return const [];
    final matches = <CommunitySegment>[
      for (final s in segments)
        if (!s.resolved && overlap(line, s.points) >= lineOverlap) s,
    ];
    if (matches.isEmpty) return const [];
    final cum = Geo.cumulative(line);
    final mid = Geo.pointAt(line, cum, cum.last / 2);
    return NearbyService.around(
      me: mid,
      radius: double.infinity,
      reports: const [],
      segments: matches,
    ).take(3).toList();
  }

  /// Fração dos pontos de [line] que ficam a até [lineTolerance] de [other].
  static double overlap(List<LatLng> line, List<LatLng> other) {
    if (line.isEmpty || other.length < 2) return 0;
    final cum = Geo.cumulative(other);
    var near = 0;
    for (final p in line) {
      if (Geo.project(p, other, cum).distance <= lineTolerance) near++;
    }
    return near / line.length;
  }
}
