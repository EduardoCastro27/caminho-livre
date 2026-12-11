import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'geo.dart';

/// Tipo de via do OpenStreetMap usada para posicionar os trechos.
enum WayKind {
  /// Rua para carros: o trecho é desenhado ao lado dela, na calçada.
  road,

  /// Calçada ou caminho de pedestres já mapeado: o trecho vai em cima dele.
  walkway,
}

/// Via do OpenStreetMap com a geometria já em coordenadas.
class OsmWay {
  OsmWay({
    required this.id,
    required this.kind,
    required this.points,
    this.halfWidth = 4,
  });

  final int id;
  final WayKind kind;
  final List<LatLng> points;

  /// Metade da largura da pista (m), do eixo ao meio-fio.
  final double halfWidth;

  late final List<double> cumulative = Geo.cumulative(points);

  late final (double, double, double, double) bounds = (
    points.map((p) => p.latitude).reduce(math.min),
    points.map((p) => p.longitude).reduce(math.min),
    points.map((p) => p.latitude).reduce(math.max),
    points.map((p) => p.longitude).reduce(math.max),
  );

  /// A via passa a menos de [meters] metros da caixa de [s, w, n, e]?
  bool near((double, double, double, double) box, double meters) {
    final dLat = meters / 110540;
    final dLng =
        meters / (111320 * math.cos(box.$1 * math.pi / 180).abs().clamp(.1, 1));
    return bounds.$1 <= box.$3 + dLat &&
        bounds.$3 >= box.$1 - dLat &&
        bounds.$2 <= box.$4 + dLng &&
        bounds.$4 >= box.$2 - dLng;
  }

  /// Largura estimada a partir das etiquetas do OpenStreetMap.
  static double halfWidthOf(Map<String, dynamic> tags) {
    final width = double.tryParse(
      '${tags['width'] ?? ''}'.replaceAll(',', '.').replaceAll('m', '').trim(),
    );
    if (width != null && width > 2 && width < 40) return width / 2;
    final lanes = int.tryParse('${tags['lanes'] ?? ''}');
    if (lanes != null && lanes > 0 && lanes < 10) return lanes * 3.2 / 2;
    return switch ('${tags['highway'] ?? ''}'.replaceAll('_link', '')) {
      'trunk' || 'primary' => 7,
      'secondary' => 6,
      'tertiary' => 5,
      'service' => 3,
      _ => 4,
    };
  }
}

/// Plano local em metros em volta de uma origem (suficiente para uma rua).
class _Frame {
  _Frame(LatLng origin)
    : lat0 = origin.latitude,
      lng0 = origin.longitude,
      cosLat = math.cos(origin.latitude * math.pi / 180);

  final double lat0, lng0, cosLat;

  math.Point<double> to(LatLng p) => math.Point(
    (p.longitude - lng0) * 111320 * cosLat,
    (p.latitude - lat0) * 110540,
  );

  LatLng from(math.Point<double> q) =>
      LatLng(lat0 + q.y / 110540, lng0 + q.x / (111320 * cosLat));
}

/// Geometria para o trecho parecer calçada: suaviza o que foi gravado,
/// encaixa na calçada mapeada ou desloca para o lado certo da rua.
class SidewalkGeometry {
  SidewalkGeometry._();

  /// Distância até a calçada mapeada para encaixar nela.
  static const walkwaySnap = 8.0;

  /// Distância até o eixo da rua para considerar que o trecho é dela.
  static const roadSnap = 18.0;

  /// Distância do meio-fio até o meio da calçada.
  static const curbToSidewalk = 1.5;

  /// Média móvel que tira o zigue-zague do GPS. As pontas ficam no lugar.
  static List<LatLng> smooth(List<LatLng> points, {int radius = 2}) {
    if (points.length < 3 || radius < 1) return List.of(points);
    final out = <LatLng>[points.first];
    for (var i = 1; i < points.length - 1; i++) {
      final from = math.max(0, i - radius);
      final to = math.min(points.length - 1, i + radius);
      var lat = 0.0, lng = 0.0;
      for (var j = from; j <= to; j++) {
        lat += points[j].latitude;
        lng += points[j].longitude;
      }
      final n = to - from + 1;
      out.add(LatLng(lat / n, lng / n));
    }
    out.add(points.last);
    return out;
  }

  /// Douglas-Peucker: tira os pontos que quase não mudam o desenho.
  static List<LatLng> simplify(List<LatLng> points, double toleranceMeters) {
    if (points.length < 3) return List.of(points);
    final frame = _Frame(points.first);
    final xy = points.map(frame.to).toList();
    final keep = List<bool>.filled(points.length, false)
      ..[0] = true
      ..[points.length - 1] = true;
    final stack = <(int, int)>[(0, points.length - 1)];
    while (stack.isNotEmpty) {
      final (a, b) = stack.removeLast();
      var worst = 0.0;
      var index = -1;
      for (var i = a + 1; i < b; i++) {
        final d = _distanceToSegment(xy[i], xy[a], xy[b]);
        if (d > worst) {
          worst = d;
          index = i;
        }
      }
      if (index != -1 && worst > toleranceMeters) {
        keep[index] = true;
        stack
          ..add((a, index))
          ..add((index, b));
      }
    }
    return [
      for (var i = 0; i < points.length; i++)
        if (keep[i]) points[i],
    ];
  }

  /// Pontos a cada [step] metros ao longo da linha.
  static List<LatLng> resample(List<LatLng> points, double step) {
    if (points.length < 2) return List.of(points);
    final cum = Geo.cumulative(points);
    final total = cum.last;
    if (total <= step) return [points.first, points.last];
    final out = <LatLng>[];
    for (var d = 0.0; d < total; d += step) {
      out.add(Geo.pointAt(points, cum, d));
    }
    out.add(points.last);
    return out;
  }

  /// Tira pontos repetidos (GPS parado) e suaviza.
  static List<LatLng> clean(List<LatLng> raw) {
    final unique = <LatLng>[];
    for (final p in raw) {
      if (unique.isEmpty || Geo.meters(unique.last, p) >= 0.8) unique.add(p);
    }
    if (unique.length < 3) return unique;
    return simplify(smooth(unique), 1.2);
  }

  /// Distância com sinal de [p] até [line]: positiva à esquerda do sentido
  /// da linha, negativa à direita.
  static double signedDistance(LatLng p, List<LatLng> line) {
    if (line.length < 2) return 0;
    final proj = Geo.project(p, line, Geo.cumulative(line));
    final i = proj.segmentIndex;
    final frame = _Frame(p);
    final a = frame.to(line[i]), b = frame.to(line[i + 1]);
    final cross = (b.x - a.x) * (0 - a.y) - (b.y - a.y) * (0 - a.x);
    return cross >= 0 ? proj.distance : -proj.distance;
  }

  /// Linha paralela a [meters] metros (positivo = à esquerda do sentido).
  static List<LatLng> offset(List<LatLng> line, double meters) {
    if (line.length < 2 || meters == 0) return List.of(line);
    final frame = _Frame(line.first);
    final xy = line.map(frame.to).toList();
    math.Point<double>? normal(int a, int b) {
      final dx = xy[b].x - xy[a].x, dy = xy[b].y - xy[a].y;
      final len = math.sqrt(dx * dx + dy * dy);
      return len < 1e-6 ? null : math.Point(-dy / len, dx / len);
    }

    final out = <LatLng>[];
    for (var i = 0; i < xy.length; i++) {
      final before = i > 0 ? normal(i - 1, i) : null;
      final after = i < xy.length - 1 ? normal(i, i + 1) : null;
      final n1 = before ?? after, n2 = after ?? before;
      if (n1 == null || n2 == null) {
        out.add(line[i]);
        continue;
      }
      var nx = n1.x + n2.x, ny = n1.y + n2.y;
      final len = math.sqrt(nx * nx + ny * ny);
      if (len < 1e-6) {
        nx = n1.x;
        ny = n1.y;
      } else {
        nx /= len;
        ny /= len;
      }
      // Na esquina a paralela precisa de um pouco mais de distância (miter),
      // com limite para não criar pontas.
      final cos = (nx * n1.x + ny * n1.y).clamp(.5, 1.0);
      final d = meters / cos;
      out.add(frame.from(math.Point(xy[i].x + nx * d, xy[i].y + ny * d)));
    }
    return out;
  }

  /// Posição do trecho para o desenho: em cima da calçada mapeada quando
  /// existe, ao lado da rua (no lado em que a pessoa caminhou) quando só a
  /// rua está mapeada, ou só suavizado quando não há nada por perto.
  static List<LatLng> place(List<LatLng> raw, List<OsmWay> ways) {
    final cleaned = clean(raw);
    if (cleaned.length < 2 || ways.isEmpty) return cleaned;
    final samples = resample(cleaned, 4);
    final box = boxOf(cleaned);
    final nearby = ways.where(
      (w) => w.points.length > 1 && w.near(box, roadSnap),
    );
    final walkways = nearby.where((w) => w.kind == WayKind.walkway).toList();
    final roads = nearby.where((w) => w.kind == WayKind.road).toList();
    if (walkways.isEmpty && roads.isEmpty) return cleaned;

    // Lado da rua de cada via, decidido pela maioria dos pontos (um ponto
    // ruidoso perto do eixo não troca o lado).
    final sideVotes = <int, double>{};
    final matches = <(LatLng, OsmWay?, double)>[];
    for (final p in samples) {
      final walk = _nearest(p, walkways, walkwaySnap);
      if (walk != null) {
        matches.add((p, walk.$1, 0));
        continue;
      }
      final road = _nearest(p, roads, roadSnap);
      if (road == null) {
        matches.add((p, null, 0));
        continue;
      }
      final signed = signedDistance(p, road.$1.points);
      sideVotes[road.$1.id] = (sideVotes[road.$1.id] ?? 0) + signed.sign;
      matches.add((p, road.$1, signed));
    }

    final placed = <LatLng>[];
    for (final (p, way, _) in matches) {
      if (way == null) {
        placed.add(p);
      } else if (way.kind == WayKind.walkway) {
        placed.add(
          Geo.pointAt(
            way.points,
            way.cumulative,
            Geo.project(p, way.points, way.cumulative).along,
          ),
        );
      } else {
        final side = (sideVotes[way.id] ?? 0) >= 0 ? 1.0 : -1.0;
        placed.add(_beside(p, way, side * (way.halfWidth + curbToSidewalk)));
      }
    }
    return simplify(smooth(placed, radius: 1), .8);
  }

  /// Ponto ao lado da rua: projeta no eixo e anda [meters] para a esquerda
  /// (positivo) ou para a direita (negativo) do sentido da via.
  static LatLng _beside(LatLng p, OsmWay road, double meters) {
    final line = road.points;
    final proj = Geo.project(p, line, road.cumulative);
    final i = proj.segmentIndex;
    final on = Geo.pointAt(line, road.cumulative, proj.along);
    final frame = _Frame(on);
    final a = frame.to(line[i]), b = frame.to(line[i + 1]);
    final dx = b.x - a.x, dy = b.y - a.y;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 1e-6) return p;
    return frame.from(math.Point(-dy / len * meters, dx / len * meters));
  }

  static (OsmWay, double)? _nearest(
    LatLng p,
    List<OsmWay> ways,
    double maxMeters,
  ) {
    (OsmWay, double)? best;
    for (final w in ways) {
      if (w.points.length < 2) continue;
      final d = Geo.project(p, w.points, w.cumulative).distance;
      if (d <= maxMeters && (best == null || d < best.$2)) best = (w, d);
    }
    return best;
  }

  /// Caixa (sul, oeste, norte, leste) que contém os pontos.
  static (double, double, double, double) boxOf(List<LatLng> points) => (
    points.map((p) => p.latitude).reduce(math.min),
    points.map((p) => p.longitude).reduce(math.min),
    points.map((p) => p.latitude).reduce(math.max),
    points.map((p) => p.longitude).reduce(math.max),
  );

  static double _distanceToSegment(
    math.Point<double> p,
    math.Point<double> a,
    math.Point<double> b,
  ) {
    final dx = b.x - a.x, dy = b.y - a.y;
    final len2 = dx * dx + dy * dy;
    var t = len2 == 0 ? 0.0 : ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2;
    t = t.clamp(0.0, 1.0);
    final x = a.x + t * dx - p.x, y = a.y + t * dy - p.y;
    return math.sqrt(x * x + y * y);
  }
}
