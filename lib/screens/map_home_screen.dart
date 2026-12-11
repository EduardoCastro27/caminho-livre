import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../config/services_config.dart';
import '../data/queries.dart';
import '../models/community.dart';
import '../models/indicator.dart';
import '../services/feedback_service.dart';
import '../services/geo.dart';
import '../services/location_service.dart';
import '../services/nearby_service.dart';
import '../services/route_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/contribution.dart';
import '../widgets/map_layers.dart';
import 'active_navigation_screen.dart';
import 'home_shell.dart';
import 'route_details_screen.dart';

/// Início: mapa colaborativo, busca de destino e resumo da rota.
class MapHomeScreen extends StatefulWidget {
  const MapHomeScreen({super.key});

  @override
  State<MapHomeScreen> createState() => _MapHomeScreenState();
}

class _MapHomeScreenState extends State<MapHomeScreen> {
  final _map = MapController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _routes = RouteService();

  StreamSubscription<Position>? _positionSub;
  StreamSubscription<List<CommunityReport>>? _reportsSub;
  StreamSubscription<List<CommunitySegment>>? _segmentsSub;

  LatLng? _me;
  List<CommunityReport> _reports = const [];
  List<CommunitySegment> _segments = const [];

  List<Place> _results = const [];
  Place? _destination;
  List<AccessibleRoute> _plans = const [];
  int _selected = 0;
  bool _busy = false;
  String? _error;

  /// Aviso informativo (não é erro): GPS indisponível, usando o centro do mapa.
  String? _gpsNote;

  /// Distância (m) em que um obstáculo à frente gera aviso antecipado.
  static const _approachMeters = 150.0;

  /// Perguntas "ainda existe?" só para registros por onde a pessoa passa.
  static const _promptMeters = 150.0;

  /// Direção do deslocamento (graus), quando conhecida.
  double? _heading;

  /// Precisão do GPS (m), para o círculo em volta da pessoa.
  double? _accuracy;

  LatLng? _camCenter;
  LatLngBounds? _viewBounds;
  Timer? _camTimer;

  /// Registros já avisados ao se aproximar, nesta sessão.
  final Set<String> _alerted = {};

  /// Registros de risco que estavam dentro do raio na última atualização.
  Set<String> _inRadius = {};
  bool _greeted = false;
  bool _reportsLoaded = false;

  AppState get _state => AppState.instance;

  @override
  void initState() {
    super.initState();
    _state.addListener(_onState);
    _startLocation();
    if (_state.firebaseReady) {
      final feed = RegionFeed.instance;
      _reports = feed.reports;
      _segments = feed.segments;
      // Enquanto o GPS não responde, carrega a região do centro padrão.
      feed.focus(feed.center ?? LocationService.fallbackCenter);
      _reportsSub = feed.reportsStream.listen((r) {
        setState(() {
          _reports = r;
          _reportsLoaded = true;
        });
        _checkSurroundings();
      }, onError: (_) {});
      _segmentsSub = feed.segmentsStream.listen(
        (s) => setState(() => _segments = s),
        onError: (_) {},
      );
    }
  }

  void _onState() {
    if (!mounted) return;
    // Rotas são do modo guiado: ao trocar para o modo guia, saem do mapa.
    if (_state.isGuideMode && (_plans.isNotEmpty || _results.isNotEmpty)) {
      _plans = const [];
      _results = const [];
      _destination = null;
      _search.clear();
    }
    setState(() {});
  }

  /// No modo guia os alertas aparecem só na tela, sem voz nem vibração.
  bool get _assistive => !_state.isGuideMode;

  Future<void> _startLocation() async {
    final result = await LocationService.current();
    if (!mounted) return;
    if (result.latLng != null) {
      final firstFix = _me == null;
      if (_state.firebaseReady) RegionFeed.instance.focus(result.latLng!);
      setState(() {
        _me = result.latLng;
        _accuracy = result.position?.accuracy;
        _gpsNote = null;
      });
      if (firstFix) {
        _showCoverage();
      } else {
        _safeMove(result.latLng!, 16);
      }
      _checkSurroundings();
      await _positionSub?.cancel();
      _positionSub = LocationService.follow(distanceFilter: 8)
          .listen(_onPosition, onError: (_) {});
    } else if (result.error != null) {
      setState(() => _gpsNote = result.error);
    }
  }

  void _onPosition(Position p) {
    if (!mounted) return;
    final next = LatLng(p.latitude, p.longitude);
    if (_state.firebaseReady) RegionFeed.instance.focus(next);
    final heading = NearbyService.heading(
      current: next,
      previous: _me,
      gpsHeading: p.heading,
      speed: p.speed,
    );
    setState(() {
      _me = next;
      _accuracy = p.accuracy;
      _heading = heading ?? _heading;
    });
    _checkSurroundings();
  }

  /// Enquadra o círculo do raio inteiro na tela.
  void _showCoverage() {
    final me = _me;
    if (me == null) return;
    const d = Distance();
    final r = _state.alertRadius;
    try {
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints([
            d.offset(me, r, 0),
            d.offset(me, r, 90),
            d.offset(me, r, 180),
            d.offset(me, r, 270),
          ]),
          padding: const EdgeInsets.fromLTRB(16, 120, 16, 90),
        ),
      );
    } catch (_) {}
  }

  /// O mapa está mostrando outra região (planejamento), longe do raio.
  bool get _exploring {
    final me = _me;
    if (me == null || _plans.isNotEmpty) return true;
    final center = _camCenter;
    return center != null && Geo.meters(center, me) > _state.alertRadius * .9;
  }

  /// Alertas em tempo real fazem sentido só com o Início visível.
  bool get _onScreen =>
      homeTab.value == 0 && (ModalRoute.of(context)?.isCurrent ?? true);

  List<NearbyItem> get _nearby => _me == null
      ? const []
      : NearbyService.around(
          me: _me!,
          radius: _state.alertRadius,
          reports: _reports,
          segments: _segments,
          heading: _heading,
        );

  /// Avisa sobre o que entra no raio e, principalmente, o que vem à frente.
  void _checkSurroundings() {
    if (_me == null || !_onScreen || _plans.isNotEmpty) return;
    final hazards = _nearby.where((i) => i.isHazard && !i.record.resolved);
    final inside = {for (final i in hazards) i.key};

    if (!_greeted && _reportsLoaded) {
      _greeted = true;
      _inRadius = inside;
      final blocked = hazards
          .where((i) => i.level == IndicatorLevel.blocked)
          .length;
      final caution = hazards.length - blocked;
      _state.announce(
        hazards.isEmpty
            ? 'Nada sinalizado no raio de '
                  '${NearbyService.radiusLabel(_state.alertRadius)}.'
            : 'No raio de ${NearbyService.radiusLabel(_state.alertRadius)}: '
                  '${_count(blocked, 'trecho inacessível', 'trechos inacessíveis')}'
                  ' e ${_count(caution, 'de atenção', 'de atenção')}.',
        speakIt: false,
        assistive: _assistive,
      );
    } else if (_greeted) {
      // Novos registros que entraram no raio, na direção do deslocamento.
      final entered = hazards
          .where((i) => i.ahead && !_inRadius.contains(i.key))
          .toList();
      _inRadius = inside;
      if (entered.isNotEmpty) {
        final top = entered.first;
        _state.announce(
          '${top.level.colorName} à frente, a '
          '${Geo.spokenDistance(top.distance)}: ${top.title}.',
          tone: top.level == IndicatorLevel.blocked
              ? AlertTone.danger
              : AlertTone.warning,
          speakIt: top.level == IndicatorLevel.blocked,
          assistive: _assistive,
        );
      }
    }

    // Aviso antecipado ao se aproximar (uma vez por registro).
    for (final item in hazards) {
      if (_alerted.contains(item.key)) continue;
      final close =
          (item.ahead && item.distance <= _approachMeters) ||
          item.distance <= 40;
      if (!close) continue;
      _alerted.add(item.key);
      _state.announce(
        'Atenção: ${item.level.label.toLowerCase()} a '
        '${Geo.spokenDistance(item.distance)}'
        '${item.ahead ? ' à frente' : ''}: ${item.title}.',
        tone: item.level == IndicatorLevel.blocked
            ? AlertTone.danger
            : AlertTone.warning,
        assistive: _assistive,
      );
      break; // Um aviso por vez.
    }
  }

  static String _count(int n, String one, String many) =>
      n == 0 ? 'nenhum $one' : (n == 1 ? '1 $one' : '$n $many');

  void _onCamera(MapCamera camera, bool hasGesture) {
    _camTimer?.cancel();
    _camTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() {
        _camCenter = camera.center;
        _viewBounds = camera.visibleBounds;
      });
      // Olhando outra área do mapa: carrega os registros de lá.
      if (_state.firebaseReady) {
        final me = _me;
        RegionFeed.instance.focus(
          _exploring || me == null ? camera.center : me,
        );
      }
    });
  }

  void _chooseRadius() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => _RadiusSheet(
        onShowArea: () {
          Navigator.pop(context);
          _showCoverage();
        },
      ),
    ).whenComplete(() {
      if (!mounted) return;
      _inRadius = {};
      _greeted = false;
      _checkSurroundings();
    });
  }

  /// Busca o endereço cadastrado no perfil e traça a rota até ele.
  Future<void> _goHome() async {
    final p = _state.profile;
    final query = [
      '${p.street} ${p.number}'.trim(),
      p.neighborhood,
      p.cep,
    ].where((s) => s.trim().isNotEmpty).join(', ');
    setState(() => _busy = true);
    try {
      final results = await _routes.search(query, near: _me);
      if (!mounted) return;
      if (results.isEmpty) {
        _state.announce('Não encontramos o endereço de casa no mapa.');
        return;
      }
      final home = results.first;
      await _choose(Place('Casa', home.point, detail: home.detail));
    } on RouteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _camTimer?.cancel();
    _state.removeListener(_onState);
    _reportsSub?.cancel();
    _segmentsSub?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final query = _search.text.trim();
    if (query.length < 3) {
      showMessage(context, 'Digite pelo menos 3 letras do destino.');
      return;
    }
    _searchFocus.unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _results = const [];
    });
    try {
      final results = await _routes.search(query, near: _me);
      if (!mounted) return;
      setState(() => _results = results);
      if (results.isEmpty) {
        _state.announce('Nenhum lugar encontrado para "$query".');
      } else if (results.length == 1) {
        await _choose(results.first);
      } else {
        _state.announce(
          '${results.length} lugares encontrados. Escolha o destino na lista.',
          speakIt: false,
        );
      }
    } on RouteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose(Place place) async {
    _searchFocus.unfocus();
    setState(() {
      _destination = place;
      _results = const [];
      _search.text = place.name;
    });
    if (place.name != 'Casa') _state.addRecent(place);
    await _plan();
  }

  Future<void> _plan() async {
    final dest = _destination;
    if (dest == null) return;
    var from = _me;
    if (from == null) {
      final r = await LocationService.current();
      from = r.latLng;
      if (from == null) {
        // Sem GPS: planeja a partir do centro do mapa, que a pessoa pode
        // arrastar até o ponto de partida desejado.
        try {
          from = _map.camera.center;
        } catch (_) {
          from = LocationService.fallbackCenter;
        }
        if (mounted) {
          setState(
            () => _gpsNote =
                'Sem GPS: a rota parte do centro do mapa. '
                'Arraste o mapa até onde você está e busque de novo.',
          );
        }
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final (reports, segments) = _state.firebaseReady
          ? await RegionFeed.instance.between(from, dest.point)
          : (_reports, _segments);
      final plans = await _routes.plan(
        from: from,
        to: dest.point,
        reports: reports,
        segments: segments,
        profile: _state.profile,
      );
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _selected = 0;
      });
      _fit(plans.first);
      _announceRoute(plans.first);
    } on RouteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _safeMove(LatLng point, double zoom) {
    try {
      _map.move(point, zoom);
    } catch (_) {
      // O mapa ainda não foi desenhado.
    }
  }

  void _fit(AccessibleRoute route) {
    final bounds = boundsOf(route.points);
    if (bounds == null) return;
    try {
      _map.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.fromLTRB(40, 140, 72, 300),
        ),
      );
    } catch (_) {}
  }

  void _announceRoute(AccessibleRoute route) {
    final tone = switch (route.overall) {
      IndicatorLevel.safe => AlertTone.success,
      IndicatorLevel.caution => AlertTone.warning,
      IndicatorLevel.blocked => AlertTone.danger,
    };
    _state.announce(
      'Rota ${route.isRecommended ? 'recomendada' : ''} até ${_destination?.name}: '
      '${route.metrics.replaceAll('•', ',')}. ${route.summary}',
      tone: tone,
    );
  }

  void _clearRoute() {
    setState(() {
      _plans = const [];
      _destination = null;
      _search.clear();
    });
  }

  void _showReport(CommunityReport report) => _showRecord(
    record: report,
    level: report.effectiveLevel,
    type: report.type,
    kind: 'Ponto',
    title: report.reason,
    address: report.address,
  );

  void _showItem(NearbyItem item) => switch (item.record) {
    final CommunityReport r => _showReport(r),
    final CommunitySegment s => _showSegment(s),
    _ => null,
  };

  void _showSegment(CommunitySegment segment) => _showRecord(
    record: segment,
    level: segment.level ?? IndicatorLevel.caution,
    type: segment.type,
    kind: 'Trecho',
    title: segment.reason,
    address: segment.address,
  );

  /// Detalhe de um registro da comunidade, com data, foto e validação.
  void _showRecord({
    required CommunityRecord record,
    required IndicatorLevel level,
    required ProblemType type,
    required String kind,
    required String title,
    required String address,
  }) {
    // O nível ajustado ao perfil de saúde é do modo guiado.
    final personal = _assistive
        ? _state.profile.personalLevel(level, type)
        : level;
    final note = _assistive ? _state.profile.personalNote(type) : null;
    _state.announce(
      '$kind ${personal.label}: $title. $address.'
      '${record.possiblyOutdated ? ' Possivelmente desatualizado.' : ''}',
      speakIt: true,
      assistive: _assistive,
    );
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IndicatorBadge(
                  level: personal,
                  label: '$kind • ${personal.label}',
                  solid: true,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              if (record.conditions.isNotEmpty &&
                  record.conditionsLabel != title)
                Text(record.conditionsLabel),
              if (address.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(address),
              ],
              const SizedBox(height: 8),
              FreshnessInfo(record: record),
              if (note != null) ...[
                const SizedBox(height: 12),
                LevelCard(level: personal, child: Text(note)),
              ],
              if (record.resolved) ...[
                const SizedBox(height: 12),
                const Text(
                  'A comunidade informou que este problema foi resolvido.',
                ),
              ],
              RecordPhotoButton(record: record),
              if (!record.resolved) ...[
                const SizedBox(height: 12),
                const Text(
                  'Passou por aqui?',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                ValidationButtons(record: record),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _openDetails() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RouteDetailsScreen(
          routes: _plans,
          initialIndex: _selected,
          destinationName: _destination?.name ?? 'Destino',
        ),
      ),
    );
  }

  void _start() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ActiveNavigationScreen(
          route: _plans[_selected],
          destinationName: _destination!.name,
          alternatives: _plans,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hideBlocked = _state.profile.avoidBlocked;
    final current = _plans.isEmpty ? null : _plans[_selected];
    final radius = _state.alertRadius;
    final exploring = _exploring;
    final nearby = _nearby;

    bool visible(LatLng p) {
      final me = _me;
      if (me != null && Geo.meters(me, p) <= radius) return true;
      if (!exploring) return false;
      return _viewBounds?.contains(p) ?? true;
    }

    final reports = _reports.where((r) => visible(r.point)).toList();
    final segments = _segments
        .where(
          (s) =>
              (_me != null &&
                  Geo.meters(_me!, Geo.nearestOn(_me!, s.points)) <= radius) ||
              (exploring && s.points.any(visible)),
        )
        .toList();

    final hazards = nearby
        .where((i) => i.isHazard && !i.record.resolved)
        .toList();
    final answered = _state.answeredValidations;
    final snoozed = _state.snoozedValidations;
    final prompt = !_state.isRegistered || current != null || exploring
        ? null
        : nearby
              .where(
                (i) =>
                    !i.record.resolved &&
                    i.distance <= math.min(radius, _promptMeters) &&
                    !answered.contains(i.key) &&
                    !snoozed.contains(i.key),
              )
              .firstOrNull;

    return Scaffold(
      body: Stack(
        children: [
          Semantics(
            label:
                'Mapa de acessibilidade. ${reports.length} obstáculos e '
                '${segments.length} trechos '
                '${exploring ? "nesta área" : "no raio de ${NearbyService.radiusLabel(radius)}"}. '
                '${_assistive ? 'Use a busca para planejar uma rota.' : ''}',
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _me ?? LocationService.fallbackCenter,
                initialZoom: 15,
                onPositionChanged: _onCamera,
                onMapReady: _showCoverage,
              ),
              children: [
                osmTiles(),
                if (_me != null)
                  CoverageCircleLayer(center: _me!, radius: radius),
                CommunitySegmentsLayer(
                  segments: segments,
                  hideBlocked: hideBlocked,
                  onTap: _showSegment,
                ),
                const CrossingsLayer(),
                if (_me != null && (_accuracy ?? 0) > 0)
                  AccuracyLayer(center: _me!, meters: _accuracy!),
                for (final (i, plan) in _plans.indexed)
                  if (i != _selected) RouteLayer(route: plan, faded: true),
                if (current != null) RouteLayer(route: current),
                CommunityReportsLayer(
                  reports: reports,
                  onTap: _showReport,
                  hideBlocked: hideBlocked && current == null,
                ),
                MarkerLayer(
                  markers: [
                    if (_me != null)
                      Marker(
                        point: _me!,
                        width: 34,
                        height: 34,
                        child: UserHeadingMarker(heading: _heading),
                      ),
                    if (current != null && _me == null)
                      Marker(
                        point: current.points.first,
                        width: 30,
                        height: 30,
                        child: Semantics(
                          label: 'Ponto de partida',
                          child: Icon(
                            Icons.trip_origin_rounded,
                            size: 30,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    if (_destination != null)
                      Marker(
                        point: _destination!.point,
                        width: 48,
                        height: 48,
                        alignment: Alignment.topCenter,
                        child: Semantics(
                          label: 'Destino: ${_destination!.name}',
                          child: Icon(
                            Icons.location_on_rounded,
                            size: 48,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                  ],
                ),
                const RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution(ServicesConfig.tileAttribution),
                  ],
                ),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_assistive)
                    _SearchBar(
                      controller: _search,
                      focusNode: _searchFocus,
                      busy: _busy,
                      hasRoute: _plans.isNotEmpty,
                      onSearch: _runSearch,
                      onClear: _clearRoute,
                    )
                  else
                    const _GuideModeHeader(),
                  if (_results.isNotEmpty) _ResultsList(_results, _choose),
                  if (_assistive &&
                      _plans.isEmpty &&
                      _results.isEmpty &&
                      !_busy)
                    ListenableBuilder(
                      listenable: _state,
                      builder: (context, _) => _QuickDestinations(
                        hasHome:
                            _state.profile.street.trim().isNotEmpty ||
                            _state.profile.cep.trim().isNotEmpty,
                        recents: _state.recents,
                        onHome: _goHome,
                        onPlace: _choose,
                      ),
                    ),
                  if (_error != null)
                    _Notice(
                      icon: Icons.wifi_off_rounded,
                      text: _error!,
                      onClose: () => setState(() => _error = null),
                    ),
                  if (_gpsNote != null)
                    _Notice(
                      icon: Icons.location_disabled_rounded,
                      text: _gpsNote!,
                      actionLabel: 'Tentar GPS',
                      onAction: _startLocation,
                      onClose: () => setState(() => _gpsNote = null),
                    ),
                  if (_plans.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const LevelLegend(compact: true),
                          if (_state.canSwitchRole)
                            _MapChip(
                              icon: _assistive
                                  ? Icons.volunteer_activism_rounded
                                  : Icons.directions_walk_rounded,
                              label: _assistive
                                  ? 'Trocar para modo guia'
                                  : 'Trocar para modo guiado',
                              tooltip:
                                  'Você usa o app das duas formas. '
                                  'Toque para trocar de modo.',
                              onTap: _state.switchRole,
                            ),
                          if (_me != null)
                            _MapChip(
                              icon: Icons.radar_rounded,
                              label:
                                  'Raio ${NearbyService.radiusLabel(radius)}',
                              tooltip: 'Mudar o raio de cobertura',
                              onTap: _chooseRadius,
                            ),
                          if (_me != null && exploring)
                            _MapChip(
                              icon: Icons.near_me_rounded,
                              label: 'Voltar para perto de mim',
                              tooltip:
                                  'Você está vendo outra área. Toque para '
                                  'voltar ao seu raio.',
                              onTap: _showCoverage,
                            ),
                        ],
                      ),
                    ),
                  if (_plans.isEmpty &&
                      !exploring &&
                      hazards.isNotEmpty &&
                      _results.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _AheadCard(
                        item: hazards.first,
                        others: hazards.length - 1,
                        onTap: () => _showItem(hazards.first),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // Botões do mapa e resumo da rota empilhados na base: nunca se
          // sobrepõem, mesmo com texto grande.
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (prompt != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(76, 0, 12, 10),
                        child: ValidationPrompt(
                          key: ValueKey(prompt.key),
                          record: prompt.record,
                          title: prompt.title,
                          level: prompt.level,
                          distanceLabel: Geo.formatDistance(prompt.distance),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 0, 12, 12),
                      child: _MapControls(
                        onLocate: () {
                          if (_me != null) {
                            _safeMove(_me!, 17);
                            _state.announce(
                              'Mapa centralizado na sua localização.',
                              speakIt: false,
                            );
                          } else {
                            _startLocation();
                          }
                        },
                      ),
                    ),
                    if (current != null)
                      _RouteSummaryPanel(
                        plans: _plans,
                        selected: _selected,
                        destination: _destination!.name,
                        onSelect: (i) {
                          setState(() => _selected = i);
                          _fit(_plans[i]);
                          _announceRoute(_plans[i]);
                        },
                        onDetails: _openDetails,
                        onStart: _start,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Topo do mapa no modo guia: sem busca de rota, que é do modo guiado.
class _GuideModeHeader extends StatelessWidget {
  const _GuideModeHeader();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      elevation: 3,
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            Icon(Icons.volunteer_activism_rounded, color: scheme.primary),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Modo guia • Veja os trechos sinalizados e registre o que '
                'encontrar.',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              onPressed: () => homeTab.value = 1,
              child: const Text('Pedidos'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Barra de busca em formato de pílula, com botão de texto "Buscar".
class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.focusNode,
    required this.busy,
    required this.hasRoute,
    required this.onSearch,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool busy;
  final bool hasRoute;
  final VoidCallback onSearch;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: focusNode,
      builder: (context, _) {
        final focused = focusNode.hasFocus;
        return Material(
          elevation: 4,
          color: scheme.surfaceContainerLowest,
          shape: StadiumBorder(
            side: BorderSide(
              color: focused ? scheme.primary : scheme.outlineVariant,
              width: focused ? 2.5 : 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 6, 4),
            child: Row(
              children: [
                const ExcludeSemantics(child: BrandMark(size: 34)),
                const SizedBox(width: 6),
                Expanded(
                  child: Semantics(
                    hint:
                        'Digite ou use o microfone do teclado para ditar o '
                        'destino. Depois toque em Buscar.',
                    child: TextField(
                      controller: controller,
                      focusNode: focusNode,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => onSearch(),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      decoration: const InputDecoration(
                        hintText: 'Para onde vamos?',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        semanticsLabel: 'Calculando rota',
                      ),
                    ),
                  )
                else if (hasRoute)
                  IconButton(
                    tooltip: 'Limpar rota',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: onClear,
                  )
                else
                  FilledButton(
                    onPressed: onSearch,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(64, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    child: const Text('Buscar'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Atalhos: casa (endereço do perfil) e destinos recentes.
class _QuickDestinations extends StatelessWidget {
  const _QuickDestinations({
    required this.hasHome,
    required this.recents,
    required this.onHome,
    required this.onPlace,
  });

  final bool hasHome;
  final List<Place> recents;
  final VoidCallback onHome;
  final ValueChanged<Place> onPlace;

  @override
  Widget build(BuildContext context) {
    if (!hasHome && recents.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        container: true,
        label: 'Atalhos de destino',
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (hasHome)
                _QuickChip(
                  icon: Icons.home_rounded,
                  label: 'Casa',
                  tooltip: 'Traçar rota até o endereço de casa',
                  onTap: onHome,
                ),
              for (final p in recents)
                _QuickChip(
                  icon: Icons.history_rounded,
                  label: p.name,
                  tooltip: 'Destino recente: ${p.name}',
                  onTap: () => onPlace(p),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tooltip(
        message: tooltip,
        child: ActionChip(
          avatar: Icon(icon, color: scheme.primary),
          label: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          backgroundColor: scheme.surfaceContainerLowest,
          elevation: 2,
          onPressed: onTap,
        ),
      ),
    );
  }
}

/// Aviso informativo neutro (o vermelho fica reservado a bloqueios e SOS).
class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.text,
    required this.onClose,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final VoidCallback onClose;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        liveRegion: true,
        child: Material(
          color: scheme.surfaceContainerLowest,
          elevation: 3,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
            child: Row(
              children: [
                Icon(icon, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(text),
                        if (actionLabel != null)
                          TextButton(
                            onPressed: onAction,
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(48, 44),
                            ),
                            child: Text(actionLabel!),
                          ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Fechar aviso',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Coluna de botões redondos do mapa: voz, tema e minha localização.
class _MapControls extends StatelessWidget {
  const _MapControls({required this.onLocate});

  final VoidCallback onLocate;

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final voice = state.profile.feedback.voice;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!state.isGuideMode) ...[
              _RoundButton(
                icon: voice
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_rounded,
                tooltip: voice
                    ? 'Voz ativa. Toque para pausar'
                    : 'Voz pausada. Toque para ativar',
                highlighted: voice,
                onPressed: () {
                  state.toggleFeedback(voice: true);
                  state.announce(
                    voice
                        ? 'Alertas por voz desativados.'
                        : 'Alertas por voz ativados.',
                    speakIt: !voice,
                  );
                },
              ),
              const SizedBox(height: 10),
            ],
            _RoundButton(
              icon: state.darkMode
                  ? Icons.light_mode_rounded
                  : Icons.dark_mode_rounded,
              tooltip: state.darkMode
                  ? 'Usar tema claro'
                  : 'Usar tema escuro de alto contraste',
              onPressed: state.toggleDarkMode,
            ),
            const SizedBox(height: 10),
            _RoundButton(
              icon: Icons.my_location_rounded,
              tooltip: 'Centralizar na minha localização',
              onPressed: onLocate,
            ),
          ],
        );
      },
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.highlighted = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 4,
      shape: CircleBorder(side: BorderSide(color: scheme.outlineVariant)),
      color: highlighted ? scheme.primary : scheme.surfaceContainerLowest,
      child: IconButton(
        tooltip: tooltip,
        iconSize: 26,
        constraints: const BoxConstraints.tightFor(
          width: kTouchTarget,
          height: kTouchTarget,
        ),
        color: highlighted ? scheme.onPrimary : scheme.primary,
        icon: Icon(icon),
        onPressed: onPressed,
      ),
    );
  }
}

class _ResultsList extends StatelessWidget {
  const _ResultsList(this.results, this.onTap);

  final List<Place> results;
  final ValueChanged<Place> onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Card(
        elevation: 4,
        margin: EdgeInsets.zero,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .45,
          ),
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: results.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final place = results[i];
              return ListTile(
                minTileHeight: 60,
                leading: const Icon(Icons.place_outlined),
                title: Text(
                  place.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  place.detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => onTap(place),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RouteSummaryPanel extends StatelessWidget {
  const _RouteSummaryPanel({
    required this.plans,
    required this.selected,
    required this.destination,
    required this.onSelect,
    required this.onDetails,
    required this.onStart,
  });

  final List<AccessibleRoute> plans;
  final int selected;
  final String destination;
  final ValueChanged<int> onSelect;
  final VoidCallback onDetails;
  final VoidCallback onStart;

  String _label(AccessibleRoute r, int i) {
    if (r.isRecommended && r.isFastest) return 'Recomendada';
    if (r.isRecommended && r.isDetour) return 'Desvio recomendado';
    if (r.isRecommended) return 'Adequada ao perfil';
    if (r.isFastest) return 'Mais curta';
    if (r.isDetour) return 'Desvio';
    return 'Alternativa $i';
  }

  @override
  Widget build(BuildContext context) {
    final route = plans[selected];
    final theme = Theme.of(context);
    return Card(
      elevation: 8,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Até $destination',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          route.metrics,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IndicatorBadge(level: route.overall),
              ],
            ),
            if (plans.length > 1) ...[
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (i, plan) in plans.indexed)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          avatar: Icon(
                            plan.overall.icon,
                            color: plan.overall.color(context),
                          ),
                          label: Text(_label(plan, i)),
                          tooltip:
                              '${_label(plan, i)}: ${plan.metrics}. '
                              '${plan.overall.label}',
                          selected: i == selected,
                          onSelected: (_) => onSelect(i),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(route.summary, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onDetails,
                    child: const Text('Ver trechos'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onStart,
                    icon: const Icon(Icons.navigation_rounded),
                    label: const Text('Iniciar'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MapChip extends StatelessWidget {
  const _MapChip({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: ActionChip(
        avatar: Icon(icon, color: scheme.primary),
        label: Text(label),
        backgroundColor: scheme.surfaceContainerLowest,
        elevation: 2,
        onPressed: onTap,
      ),
    );
  }
}

/// O que é mais importante ao redor agora: perto, à frente e vermelho antes.
class _AheadCard extends StatelessWidget {
  const _AheadCard({
    required this.item,
    required this.others,
    required this.onTap,
  });

  final NearbyItem item;
  final int others;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final where = item.ahead ? 'À frente' : 'Perto de você';
    return Semantics(
      button: true,
      label:
          '$where, a ${Geo.spokenDistance(item.distance)}: '
          '${item.level.colorName}, ${item.level.label}. ${item.title}.'
          '${others > 0 ? ' Mais $others no raio.' : ''} Toque para detalhes.',
      excludeSemantics: true,
      child: Material(
        elevation: 4,
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 40,
                  child: WarningPin(level: item.level, size: 40),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$where • ${Geo.formatDistance(item.distance)}',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
                if (others > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      '+$others',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Escolha do raio de cobertura (também disponível no Perfil).
class _RadiusSheet extends StatelessWidget {
  const _RadiusSheet({required this.onShowArea});

  final VoidCallback onShowArea;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Raio de cobertura',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            const Text(
              'O mapa mostra e avisa sobre trechos dentro desta distância de '
              'você. A pé ou em cadeira de rodas, um raio menor deixa o mapa '
              'mais simples.',
            ),
            const SizedBox(height: 12),
            const RadiusPicker(),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onShowArea,
              icon: const Icon(Icons.zoom_out_map_rounded),
              label: const Text('Ver a área inteira no mapa'),
            ),
          ],
        ),
      ),
    );
  }
}
