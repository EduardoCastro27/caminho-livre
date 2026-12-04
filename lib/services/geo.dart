import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Funções geométricas simples (projeção equirretangular local), suficientes
/// para distâncias de caminhada em áreas urbanas.
class Geo {
  Geo._();

  static const _distance = Distance();

  static double meters(LatLng a, LatLng b) =>
      _distance.as(LengthUnit.Meter, a, b);

  /// Distância acumulada no início de cada vértice da linha.
  static List<double> cumulative(List<LatLng> line) {
    final out = List<double>.filled(line.length, 0);
    for (var i = 1; i < line.length; i++) {
      out[i] = out[i - 1] + meters(line[i - 1], line[i]);
    }
    return out;
  }

  /// Projeta [p] na linha: devolve a distância até ela e a posição ao longo
  /// dela (em metros desde o início).
  static Projection project(LatLng p, List<LatLng> line, List<double> cum) {
    if (line.isEmpty) return const Projection(double.infinity, 0, 0);
    if (line.length == 1) return Projection(meters(p, line.first), 0, 0);
    final cosLat = math.cos(p.latitude * math.pi / 180);
    double x(LatLng q) => (q.longitude - p.longitude) * 111320 * cosLat;
    double y(LatLng q) => (q.latitude - p.latitude) * 110540;

    var best = double.infinity;
    var bestAlong = 0.0;
    var bestIndex = 0;
    for (var i = 0; i < line.length - 1; i++) {
      final ax = x(line[i]), ay = y(line[i]);
      final bx = x(line[i + 1]), by = y(line[i + 1]);
      final dx = bx - ax, dy = by - ay;
      final len2 = dx * dx + dy * dy;
      var t = len2 == 0 ? 0.0 : -(ax * dx + ay * dy) / len2;
      t = t.clamp(0.0, 1.0);
      final px = ax + t * dx, py = ay + t * dy;
      final d = math.sqrt(px * px + py * py);
      if (d < best) {
        best = d;
        bestAlong = cum[i] + t * (cum[i + 1] - cum[i]);
        bestIndex = i;
      }
    }
    return Projection(best, bestAlong, bestIndex);
  }

  /// Ponto da linha a [along] metros do início.
  static LatLng pointAt(List<LatLng> line, List<double> cum, double along) {
    if (line.isEmpty) return const LatLng(0, 0);
    if (along <= 0) return line.first;
    for (var i = 1; i < line.length; i++) {
      if (cum[i] >= along) {
        final span = cum[i] - cum[i - 1];
        final t = span == 0 ? 0.0 : (along - cum[i - 1]) / span;
        return LatLng(
          line[i - 1].latitude + (line[i].latitude - line[i - 1].latitude) * t,
          line[i - 1].longitude +
              (line[i].longitude - line[i - 1].longitude) * t,
        );
      }
    }
    return line.last;
  }

  /// Recorta a linha entre duas posições ao longo dela.
  static List<LatLng> slice(
    List<LatLng> line,
    List<double> cum,
    double from,
    double to,
  ) {
    final out = <LatLng>[pointAt(line, cum, from)];
    for (var i = 0; i < line.length; i++) {
      if (cum[i] > from && cum[i] < to) out.add(line[i]);
    }
    out.add(pointAt(line, cum, to));
    return out;
  }

  /// Rumo (0 = norte, 90 = leste) de [a] para [b], em graus.
  static double bearing(LatLng a, LatLng b) {
    final lat1 = a.latitude * math.pi / 180;
    final lat2 = b.latitude * math.pi / 180;
    final dLng = (b.longitude - a.longitude) * math.pi / 180;
    final y = math.sin(dLng) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  /// Menor diferença entre dois rumos (0 a 180 graus).
  static double angleBetween(double a, double b) {
    final d = (a - b).abs() % 360;
    return d > 180 ? 360 - d : d;
  }

  /// Ponto da linha mais próximo de [p].
  static LatLng nearestOn(LatLng p, List<LatLng> line) {
    final cum = cumulative(line);
    return pointAt(line, cum, project(p, line, cum).along);
  }

  static String formatDistance(double meters) {
    if (meters < 1000) return '${(meters / 10).round() * 10} m';
    return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  static String spokenDistance(double meters) {
    if (meters < 1000) return '${(meters / 10).round() * 10} metros';
    return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} quilômetros';
  }

  static String formatDuration(double seconds) {
    final minutes = (seconds / 60).round();
    if (minutes < 60) return '${math.max(1, minutes)} min';
    return '${minutes ~/ 60} h ${minutes % 60} min';
  }
}

class Projection {
  const Projection(this.distance, this.along, this.segmentIndex);

  /// Distância (m) do ponto até a linha.
  final double distance;

  /// Posição (m) ao longo da linha.
  final double along;

  final int segmentIndex;
}
