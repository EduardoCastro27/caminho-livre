import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config/services_config.dart';
import 'geo.dart';
import 'sidewalk_geometry.dart';

/// Ruas, calçadas e faixas de pedestres de uma área do mapa.
class StreetCell {
  const StreetCell({required this.ways, required this.crossings});

  final List<OsmWay> ways;
  final List<LatLng> crossings;

  static const empty = StreetCell(ways: [], crossings: []);

  /// Lê a resposta do Overpass (`out geom`).
  static StreetCell parse(Map<String, dynamic> json) {
    final ways = <OsmWay>[];
    final crossings = <LatLng>[];
    for (final e
        in (json['elements'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()) {
      final tags = (e['tags'] as Map?)?.cast<String, dynamic>() ?? const {};
      if (e['type'] == 'node') {
        final lat = (e['lat'] as num?)?.toDouble();
        final lon = (e['lon'] as num?)?.toDouble();
        if (lat != null && lon != null) crossings.add(LatLng(lat, lon));
        continue;
      }
      if (e['type'] != 'way') continue;
      final points = [
        for (final g
            in (e['geometry'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>())
          LatLng((g['lat'] as num).toDouble(), (g['lon'] as num).toDouble()),
      ];
      if (points.length < 2) continue;
      final highway = '${tags['highway'] ?? ''}';
      final footway = '${tags['footway'] ?? ''}';
      if (footway == 'crossing' || tags['crossing'] != null) {
        // Faixa desenhada como linha: o símbolo vai no meio dela.
        final cum = Geo.cumulative(points);
        crossings.add(Geo.pointAt(points, cum, cum.last / 2));
        continue;
      }
      final walkway =
          footway == 'sidewalk' ||
          highway == 'footway' ||
          highway == 'path' ||
          highway == 'pedestrian';
      ways.add(
        OsmWay(
          id: (e['id'] as num?)?.toInt() ?? ways.length,
          kind: walkway ? WayKind.walkway : WayKind.road,
          points: points,
          halfWidth: OsmWay.halfWidthOf(tags),
        ),
      );
    }
    return StreetCell(ways: ways, crossings: _dedupe(crossings));
  }

  /// A mesma faixa pode vir como ponto e como linha.
  static List<LatLng> _dedupe(List<LatLng> points) {
    final out = <LatLng>[];
    for (final p in points) {
      if (out.every((q) => Geo.meters(p, q) > 6)) out.add(p);
    }
    return out;
  }
}

/// Dados de ruas do OpenStreetMap (Overpass), buscados por área de cerca de
/// 1 km e guardados na memória. Servem para desenhar os trechos na calçada e
/// mostrar as faixas de pedestres.
class StreetData extends ChangeNotifier {
  StreetData({http.Client? client}) : _client = client ?? http.Client();

  static final instance = StreetData();

  /// Tamanho da área (graus): cerca de 1,1 km.
  static const cellDegrees = 0.01;

  /// Quanto esperar para tentar de novo uma área que falhou.
  static const retryAfter = Duration(minutes: 2);

  final http.Client _client;
  final _cells = <String, StreetCell>{};
  final _loading = <String>{};
  final _failedAt = <String, DateTime>{};
  final _placed = <String, List<LatLng>>{};

  static String keyOf(LatLng p) =>
      '${(p.latitude / cellDegrees).floor()}_'
      '${(p.longitude / cellDegrees).floor()}';

  static Set<String> keysOf(Iterable<LatLng> points) => {
    for (final p in points) keyOf(p),
  };

  bool hasAll(Set<String> keys) => keys.every(_cells.containsKey);

  /// Busca as áreas que ainda não estão na memória (até 2 de cada vez).
  void ensure(Iterable<LatLng> points) {
    final now = DateTime.now();
    for (final key in keysOf(points)) {
      if (_cells.containsKey(key) || _loading.contains(key)) continue;
      final failed = _failedAt[key];
      if (failed != null && now.difference(failed) < retryAfter) continue;
      if (_loading.length >= 2) return;
      unawaited(_load(key));
    }
  }

  Future<void> _load(String key) async {
    _loading.add(key);
    final parts = key.split('_').map(int.parse).toList();
    final s = parts[0] * cellDegrees, w = parts[1] * cellDegrees;
    final n = s + cellDegrees, e = w + cellDegrees;
    final box =
        '${s.toStringAsFixed(5)},${w.toStringAsFixed(5)},'
        '${n.toStringAsFixed(5)},${e.toStringAsFixed(5)}';
    final query =
        '[out:json][timeout:25];('
        'way["highway"~"^(trunk|primary|secondary|tertiary|unclassified|'
        'residential|living_street|service|pedestrian|footway|path|'
        'trunk_link|primary_link|secondary_link|tertiary_link)\$"]($box);'
        'node["highway"="crossing"]($box);'
        ');out tags geom;';
    try {
      StreetCell? cell;
      // Os servidores públicos ficam lotados com frequência: tenta o
      // próximo da lista quando um falha ou devolve algo que não é JSON.
      for (final url in ServicesConfig.overpassUrls) {
        try {
          final res = await _client
              .post(
                Uri.parse(url),
                headers: {
                  if (!kIsWeb)
                    'User-Agent': 'ViaLivre/1.0 (br.com.vialivre.app)',
                },
                body: {'data': query},
              )
              .timeout(const Duration(seconds: 30));
          if (res.statusCode != 200) continue;
          final json = jsonDecode(utf8.decode(res.bodyBytes));
          cell = StreetCell.parse(json as Map<String, dynamic>);
          break;
        } catch (_) {
          continue;
        }
      }
      if (cell == null) throw Exception('overpass indisponível');
      _cells[key] = cell;
      _failedAt.remove(key);
      _placed.clear();
    } catch (_) {
      _failedAt[key] = DateTime.now();
    } finally {
      _loading.remove(key);
      notifyListeners();
    }
  }

  List<OsmWay> _waysFor(Set<String> keys) => [
    for (final k in keys) ...?_cells[k]?.ways,
  ];

  /// Trecho posicionado na calçada. Enquanto os dados da área não chegam
  /// (ou se o serviço falhar), devolve o traçado só suavizado.
  List<LatLng> placed(String id, List<LatLng> raw) {
    if (raw.length < 2) return raw;
    final cacheKey =
        '$id:${raw.length}:${raw.first.latitude}:${raw.last.longitude}';
    final hit = _placed[cacheKey];
    if (hit != null) return hit;
    final keys = keysOf(raw);
    if (!hasAll(keys)) return smoothed(id, raw);
    return _placed[cacheKey] = SidewalkGeometry.place(raw, _waysFor(keys));
  }

  final _smoothed = <String, List<LatLng>>{};

  /// Traçado gravado sem o zigue-zague do GPS.
  List<LatLng> smoothed(String id, List<LatLng> raw) {
    final cacheKey = '$id:${raw.length}:${raw.first.latitude}';
    return _smoothed[cacheKey] ??= SidewalkGeometry.clean(raw);
  }

  /// Faixas de pedestres já carregadas dentro da caixa (sul, oeste, norte,
  /// leste).
  List<LatLng> crossingsIn(double s, double w, double n, double e) => [
    for (final cell in _cells.values)
      for (final c in cell.crossings)
        if (c.latitude >= s &&
            c.latitude <= n &&
            c.longitude >= w &&
            c.longitude <= e)
          c,
  ];

  /// Faixas a até [meters] metros da linha.
  List<LatLng> crossingsAlong(List<LatLng> line, {double meters = 12}) {
    if (line.length < 2) return const [];
    final box = SidewalkGeometry.boxOf(line);
    final pad = meters / 110540;
    final cum = Geo.cumulative(line);
    return [
      for (final c in crossingsIn(
        box.$1 - pad,
        box.$2 - pad * 1.2,
        box.$3 + pad,
        box.$4 + pad * 1.2,
      ))
        if (Geo.project(c, line, cum).distance <= meters) c,
    ];
  }

  @visibleForTesting
  void put(String key, StreetCell cell) {
    _cells[key] = cell;
    _placed.clear();
    notifyListeners();
  }
}
