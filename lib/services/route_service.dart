import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config/services_config.dart';
import '../models/community.dart';
import '../models/indicator.dart';
import '../models/user_profile.dart';
import 'geo.dart';

/// Lugar encontrado na busca de destino.
class Place {
  const Place(this.name, this.point, {this.detail = ''});

  final String name;
  final String detail;
  final LatLng point;
}

/// Instrução de navegação (curva, siga em frente, chegada).
class NavStep {
  const NavStep({
    required this.instruction,
    required this.street,
    required this.along,
    required this.distance,
    required this.icon,
  });

  final String instruction;
  final String street;

  /// Posição (m) do início da manobra ao longo da rota.
  final double along;
  final double distance;
  final IconData icon;
}

/// Problema de acessibilidade que cruza a rota.
class RouteHazard {
  const RouteHazard({
    required this.title,
    required this.reason,
    required this.baseLevel,
    required this.level,
    required this.start,
    required this.end,
    required this.point,
    this.type,
    this.personalNote,
  });

  final String title;
  final String reason;
  final IndicatorLevel baseLevel;

  /// Nível já ajustado ao perfil da pessoa.
  final IndicatorLevel level;
  final double start;
  final double end;
  final LatLng point;
  final ProblemType? type;
  final String? personalNote;

  String spokenAlert(double metersAhead) {
    final where = metersAhead < 15
        ? 'Agora'
        : 'Em ${Geo.spokenDistance(metersAhead)}';
    final note = personalNote == null ? '' : ' $personalNote';
    return '$where: $reason. Trecho ${level.label.toLowerCase()}.$note';
  }
}

/// Parte contínua da rota com o mesmo nível — usada na linha do tempo e no
/// desenho colorido do mapa.
class RoutePiece {
  const RoutePiece({
    required this.level,
    required this.start,
    required this.end,
    required this.title,
    required this.description,
    required this.points,
    this.hazards = const [],
  });

  final IndicatorLevel level;
  final double start;
  final double end;
  final String title;
  final String description;
  final List<LatLng> points;
  final List<RouteHazard> hazards;

  double get length => end - start;
}

class AccessibleRoute {
  AccessibleRoute({
    required this.points,
    required this.distance,
    required this.duration,
    required this.steps,
    required this.hazards,
    required this.pieces,
  }) : cumulative = Geo.cumulative(points);

  final List<LatLng> points;
  final List<double> cumulative;
  final double distance;
  final double duration;
  final List<NavStep> steps;
  final List<RouteHazard> hazards;
  final List<RoutePiece> pieces;

  /// Marcadores definidos pelo [RouteService] ao comparar alternativas.
  bool isFastest = false;
  bool isRecommended = false;

  /// Rota extra calculada para contornar um trecho bloqueado.
  bool isDetour = false;

  int get blockedCount =>
      hazards.where((h) => h.level == IndicatorLevel.blocked).length;
  int get cautionCount =>
      hazards.where((h) => h.level == IndicatorLevel.caution).length;

  IndicatorLevel get overall {
    if (blockedCount > 0) return IndicatorLevel.blocked;
    if (cautionCount > 0) return IndicatorLevel.caution;
    return IndicatorLevel.safe;
  }

  double get safeShare {
    if (distance <= 0) return 1;
    final safe = pieces
        .where((p) => p.level == IndicatorLevel.safe)
        .fold<double>(0, (sum, p) => sum + p.length);
    return (safe / distance).clamp(0, 1);
  }

  double get score => blockedCount * 10000 + cautionCount * 400 + distance;

  String get metrics =>
      '${Geo.formatDistance(distance)} • ${Geo.formatDuration(duration)}';

  String get summary {
    final pct = (safeShare * 100).round();
    if (hazards.isEmpty) {
      return '$pct% do caminho sem obstáculos registrados pela comunidade.';
    }
    final parts = <String>[
      if (blockedCount > 0)
        '$blockedCount ${blockedCount == 1 ? 'trecho bloqueado' : 'trechos bloqueados'}',
      if (cautionCount > 0)
        '$cautionCount ${cautionCount == 1 ? 'trecho de atenção' : 'trechos de atenção'}',
    ];
    final first = hazards.first;
    return '$pct% do caminho regular. ${parts.join(' e ')}. '
        'Primeiro alerta: ${first.reason} (${first.title}).';
  }
}

class RouteException implements Exception {
  const RouteException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Busca de destinos (OpenStreetMap/Nominatim), rotas a pé (OSRM da FOSSGIS)
/// e classificação de cada trecho com os registros da comunidade.
class RouteService {
  RouteService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _nominatim = ServicesConfig.nominatimUrl;
  static const _osrmFoot = ServicesConfig.osrmUrl;

  Map<String, String> get _headers => {
    'Accept-Language': 'pt-BR',
    // Navegadores não permitem definir o User-Agent.
    if (!kIsWeb) 'User-Agent': 'CaminhoLivre/1.0 (br.com.caminholivre.app)',
  };

  Future<List<Place>> search(String query, {LatLng? near}) async {
    final q = query.trim();
    if (q.length < 3) return const [];
    final params = <String, String>{
      'q': q,
      'format': 'jsonv2',
      'limit': '6',
      'countrycodes': 'br',
      'addressdetails': '0',
    };
    if (near != null) {
      const d = 0.25;
      params['viewbox'] =
          '${near.longitude - d},${near.latitude + d},${near.longitude + d},${near.latitude - d}';
    }
    final uri = Uri.parse('$_nominatim/search')
        .replace(queryParameters: params);
    final body = await _get(uri, 'Não foi possível buscar o destino.');
    final list = jsonDecode(body) as List<dynamic>;
    return [
      for (final item in list.whereType<Map<String, dynamic>>())
        if (double.tryParse('${item['lat']}') != null)
          Place(
            (item['name'] as String?)?.isNotEmpty == true
                ? item['name'] as String
                : (item['display_name'] as String).split(',').first,
            LatLng(
              double.parse('${item['lat']}'),
              double.parse('${item['lon']}'),
            ),
            detail: item['display_name'] as String? ?? '',
          ),
    ];
  }

  Future<String?> reverse(LatLng point) async {
    try {
      final uri = Uri.parse('$_nominatim/reverse').replace(
        queryParameters: {
          'lat': '${point.latitude}',
          'lon': '${point.longitude}',
          'format': 'jsonv2',
          'zoom': '18',
        },
      );
      final data = jsonDecode(await _get(uri, '')) as Map<String, dynamic>;
      final address = data['address'] as Map<String, dynamic>?;
      if (address == null) return data['display_name'] as String?;
      final road =
          address['road'] ?? address['pedestrian'] ?? address['footway'];
      final number = address['house_number'];
      final suburb = address['suburb'] ?? address['neighbourhood'];
      return [
        if (road != null) number != null ? '$road, $number' : '$road',
        ?suburb,
      ].join(' • ');
    } catch (_) {
      return null;
    }
  }

  /// Calcula rotas a pé e as classifica para o perfil informado. A primeira
  /// da lista é a recomendada.
  ///
  /// O OSRM não sabe evitar áreas. Quando todas as alternativas passam por um
  /// trecho bloqueado para a pessoa, pedimos rotas extras passando por pontos
  /// ao lado do obstáculo ([detourVias]) e elas entram na comparação.
  Future<List<AccessibleRoute>> plan({
    required LatLng from,
    required LatLng to,
    required List<CommunityReport> reports,
    required List<CommunitySegment> segments,
    required UserProfile profile,
  }) async {
    AccessibleRoute build(Map<String, dynamic> raw) =>
        _buildRoute(raw, reports, segments, profile);

    final json = await _route(
      [from, to],
      alternatives: true,
      error: 'Não foi possível calcular a rota. Verifique sua conexão.',
    );
    final routes = <AccessibleRoute>[
      for (final raw
          in (json['routes'] as List<dynamic>)
              .whereType<Map<String, dynamic>>())
        build(raw),
    ];
    if (routes.isEmpty) {
      throw const RouteException(
        'Nenhum caminho a pé encontrado até o destino.',
      );
    }

    if (routes.every((r) => r.blockedCount > 0)) {
      final best = routes.reduce((a, b) => a.score <= b.score ? a : b);
      final hazard = best.hazards.firstWhere(
        (h) => h.level == IndicatorLevel.blocked,
      );
      final vias = detourVias(
        best.points,
        best.cumulative,
        (hazard.start + hazard.end) / 2,
      );
      final shortest = routes.map((r) => r.distance).reduce(math.min);
      final detours = await Future.wait([
        for (final via in vias)
          _route([from, via, to])
              .then<AccessibleRoute?>((j) {
                final raw = (j['routes'] as List<dynamic>).firstOrNull;
                return raw is Map<String, dynamic> ? build(raw) : null;
              })
              .catchError((Object _) => null),
      ]);
      for (final d in detours.whereType<AccessibleRoute>()) {
        // Descarta desvios absurdos (ida e volta, volta ao quarteirão).
        if (d.distance <= shortest * 1.8 + 300 &&
            d.blockedCount < best.blockedCount) {
          d.isDetour = true;
          routes.add(d);
        }
      }
    }
    // Até três opções, as melhores para o perfil.
    final ranked = rank(routes, profile);
    return ranked.length > 3 ? ranked.sublist(0, 3) : ranked;
  }

  Future<Map<String, dynamic>> _route(
    List<LatLng> waypoints, {
    bool alternatives = false,
    String error = 'Não foi possível calcular a rota.',
  }) async {
    final coords = waypoints
        .map((p) => '${p.longitude},${p.latitude}')
        .join(';');
    final uri = Uri.parse('$_osrmFoot/$coords').replace(
      queryParameters: {
        'overview': 'full',
        'geometries': 'geojson',
        'steps': 'true',
        if (alternatives) 'alternatives': '3',
      },
    );
    final json = jsonDecode(await _get(uri, error)) as Map<String, dynamic>;
    if (json['code'] != 'Ok') {
      throw const RouteException(
        'Nenhum caminho a pé encontrado até o destino.',
      );
    }
    return json;
  }

  /// Pontos de passagem para contornar um obstáculo que fica a [along]
  /// metros do início da rota: dos dois lados, a 80 e a 160 m da linha.
  static List<LatLng> detourVias(
    List<LatLng> points,
    List<double> cum,
    double along,
  ) {
    if (points.length < 2) return const [];
    final total = cum.last;
    final center = Geo.pointAt(points, cum, along);
    final a = Geo.pointAt(points, cum, math.max(0, along - 25));
    final b = Geo.pointAt(points, cum, math.min(total, along + 25));
    final heading = Geo.meters(a, b) < 1
        ? Geo.bearing(points.first, points.last)
        : Geo.bearing(a, b);
    const d = Distance();
    return [
      for (final side in const [90.0, -90.0])
        for (final meters in const [80.0, 160.0])
          d.offset(center, meters, (heading + side) % 360),
    ];
  }

  /// Ordena colocando primeiro a rota mais adequada ao perfil.
  static List<AccessibleRoute> rank(
    List<AccessibleRoute> routes,
    UserProfile profile,
  ) {
    final fastest = routes.reduce((a, b) => a.distance <= b.distance ? a : b);
    fastest.isFastest = true;
    final sorted = [...routes]..sort((a, b) => a.score.compareTo(b.score));
    sorted.first.isRecommended = true;
    return sorted;
  }

  AccessibleRoute _buildRoute(
    Map<String, dynamic> raw,
    List<CommunityReport> reports,
    List<CommunitySegment> segments,
    UserProfile profile,
  ) {
    final coords =
        ((raw['geometry'] as Map<String, dynamic>)['coordinates']
                as List<dynamic>)
            .cast<List<dynamic>>()
            .map(
              (c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
            )
            .toList();
    final distance = (raw['distance'] as num).toDouble();

    final steps = <NavStep>[];
    var along = 0.0;
    final legs = (raw['legs'] as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .toList();
    for (var l = 0; l < legs.length; l++) {
      for (final step
          in (legs[l]['steps'] as List<dynamic>)
              .whereType<Map<String, dynamic>>()) {
        final d = (step['distance'] as num).toDouble();
        final maneuver = step['maneuver'] as Map<String, dynamic>;
        final type = maneuver['type'] as String? ?? '';
        // Num desvio, o ponto de passagem não é chegada nem nova partida.
        if ((type == 'arrive' && l < legs.length - 1) ||
            (type == 'depart' && l > 0)) {
          along += d;
          continue;
        }
        steps.add(
          describeManeuver(
            type: type,
            modifier: maneuver['modifier'] as String?,
            street: step['name'] as String? ?? '',
            exit: maneuver['exit'] as int?,
            along: along,
            distance: d,
          ),
        );
        along += d;
      }
    }

    return classify(
      points: coords,
      distance: distance,
      steps: steps,
      reports: reports,
      segments: segments,
      profile: profile,
    );
  }

  /// Cruza a linha da rota com os registros da comunidade. Público para testes.
  static AccessibleRoute classify({
    required List<LatLng> points,
    required double distance,
    required List<NavStep> steps,
    required List<CommunityReport> reports,
    required List<CommunitySegment> segments,
    required UserProfile profile,
  }) {
    final cum = Geo.cumulative(points);
    final total = cum.isEmpty ? 0.0 : cum.last;
    final hazards = <RouteHazard>[];
    final safeStretches = <RouteHazard>[];

    for (final report in reports) {
      final proj = Geo.project(report.point, points, cum);
      if (proj.distance > 25) continue;
      final base = report.effectiveLevel;
      final hazard = RouteHazard(
        title: report.address,
        reason: report.possiblyOutdated
            ? '${report.reason} (possivelmente desatualizado)'
            : report.reason,
        baseLevel: base,
        level: profile.personalLevel(base, report.type),
        start: math.max(0, proj.along - 10),
        end: math.min(total, proj.along + 10),
        point: report.point,
        type: report.type,
        personalNote: profile.personalNote(report.type),
      );
      (base == IndicatorLevel.safe ? safeStretches : hazards).add(hazard);
    }

    for (final segment in segments) {
      final level = segment.level;
      if (level == null) continue;
      final positions = <double>[];
      for (final p in segment.points) {
        final proj = Geo.project(p, points, cum);
        if (proj.distance <= 20) positions.add(proj.along);
      }
      // Só conta quando boa parte do trecho gravado coincide com a rota.
      if (positions.length < 2 ||
          positions.length < segment.points.length * 0.5) {
        continue;
      }
      positions.sort();
      final hazard = RouteHazard(
        title: segment.address.isEmpty
            ? 'Trecho mapeado pela comunidade'
            : segment.address,
        reason: segment.possiblyOutdated
            ? '${segment.reason} (possivelmente desatualizado)'
            : segment.reason,
        baseLevel: level,
        level: segment.conditions.isEmpty
            ? level
            : profile.personalLevel(level, segment.type),
        type: segment.conditions.isEmpty ? null : segment.type,
        personalNote: segment.conditions.isEmpty
            ? null
            : profile.personalNote(segment.type),
        start: positions.first,
        end: positions.last,
        point: Geo.pointAt(points, cum, positions.first),
      );
      (level == IndicatorLevel.safe ? safeStretches : hazards).add(hazard);
    }
    hazards.sort((a, b) => a.start.compareTo(b.start));

    final pieces = _pieces(points, cum, total, hazards, safeStretches, steps);
    final speed = profile.usesWheels || profile.difficulty == Difficulty.intense
        ? 0.9
        : profile.hasAssistiveProfile
        ? 1.05
        : 1.25;
    return AccessibleRoute(
      points: points,
      distance: distance > 0 ? distance : total,
      duration: (distance > 0 ? distance : total) / speed,
      steps: steps,
      hazards: hazards,
      pieces: pieces,
    );
  }

  static List<RoutePiece> _pieces(
    List<LatLng> points,
    List<double> cum,
    double total,
    List<RouteHazard> hazards,
    List<RouteHazard> safeStretches,
    List<NavStep> steps,
  ) {
    if (total <= 0) return const [];
    final cuts = <double>{0, total};
    for (final h in [...hazards, ...safeStretches]) {
      cuts
        ..add(h.start.clamp(0, total).toDouble())
        ..add(h.end.clamp(0, total).toDouble());
    }
    final sorted = cuts.toList()..sort();

    String streetAt(double along) {
      var name = '';
      for (final s in steps) {
        if (s.along <= along + 1) name = s.street;
      }
      return name.isEmpty ? 'Via sem nome' : name;
    }

    final raw = <RoutePiece>[];
    for (var i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i], b = sorted[i + 1];
      if (b - a < 1) continue;
      final mid = (a + b) / 2;
      final covering = hazards
          .where((h) => h.start <= mid && h.end >= mid)
          .toList();
      final safe = safeStretches.where((h) => h.start <= mid && h.end >= mid);
      final level = covering.fold<IndicatorLevel>(
        IndicatorLevel.safe,
        (acc, h) => acc.max(h.level),
      );
      final description = covering.isNotEmpty
          ? covering.map((h) => h.reason).toSet().join(' • ')
          : safe.isNotEmpty
          ? safe.first.reason
          : 'Sem obstáculos registrados pela comunidade.';
      raw.add(
        RoutePiece(
          level: level,
          start: a,
          end: b,
          title: streetAt(mid),
          description: description,
          points: Geo.slice(points, cum, a, b),
          hazards: covering,
        ),
      );
    }

    // Junta partes vizinhas iguais para a linha do tempo ficar legível.
    final merged = <RoutePiece>[];
    for (final p in raw) {
      final last = merged.isEmpty ? null : merged.last;
      if (last != null &&
          last.level == p.level &&
          last.description == p.description &&
          last.title == p.title) {
        merged[merged.length - 1] = RoutePiece(
          level: p.level,
          start: last.start,
          end: p.end,
          title: p.title,
          description: p.description,
          points: [...last.points, ...p.points.skip(1)],
          hazards: last.hazards,
        );
      } else {
        merged.add(p);
      }
    }
    return merged;
  }

  /// Converte a manobra do OSRM em uma instrução falada em português.
  static NavStep describeManeuver({
    required String type,
    required String? modifier,
    required String street,
    required double along,
    required double distance,
    int? exit,
  }) {
    final on = street.isEmpty ? '' : ' na $street';
    final by = street.isEmpty ? '' : ' pela $street';
    String turn() => switch (modifier) {
      'left' => 'Vire à esquerda',
      'right' => 'Vire à direita',
      'slight left' => 'Mantenha-se levemente à esquerda',
      'slight right' => 'Mantenha-se levemente à direita',
      'sharp left' => 'Vire acentuadamente à esquerda',
      'sharp right' => 'Vire acentuadamente à direita',
      'uturn' => 'Faça o retorno',
      _ => 'Siga em frente',
    };
    IconData icon() => switch (modifier) {
      'left' => Icons.turn_left_rounded,
      'right' => Icons.turn_right_rounded,
      'slight left' => Icons.turn_slight_left_rounded,
      'slight right' => Icons.turn_slight_right_rounded,
      'sharp left' => Icons.turn_sharp_left_rounded,
      'sharp right' => Icons.turn_sharp_right_rounded,
      'uturn' => Icons.u_turn_left_rounded,
      _ => Icons.straight_rounded,
    };

    final (String text, IconData ic) = switch (type) {
      'depart' => ('Comece a caminhar$by', Icons.navigation_rounded),
      'arrive' => ('Você chegou ao destino', Icons.flag_rounded),
      'roundabout' || 'rotary' || 'roundabout turn' => (
        exit == null
            ? 'Contorne a rotatória$by'
            : 'Na rotatória, pegue a $exitª saída$on',
        Icons.roundabout_right_rounded,
      ),
      'new name' || 'continue'
          when modifier == null || modifier == 'straight' =>
        ('Continue em frente$by', Icons.straight_rounded),
      _ => ('${turn()}$on', icon()),
    };
    return NavStep(
      instruction: text,
      street: street,
      along: along,
      distance: distance,
      icon: ic,
    );
  }

  Future<String> _get(Uri uri, String error) async {
    try {
      final res = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw RouteException(error);
      return utf8.decode(res.bodyBytes);
    } on RouteException {
      rethrow;
    } catch (_) {
      throw RouteException(error);
    }
  }
}
