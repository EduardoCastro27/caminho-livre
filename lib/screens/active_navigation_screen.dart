import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../data/queries.dart';
import '../models/indicator.dart';
import '../services/feedback_service.dart';
import '../services/geo.dart';
import '../services/location_service.dart';
import '../services/nearby_service.dart';
import '../services/screen_awake.dart';
import '../services/route_service.dart';
import '../services/street_data.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/map_layers.dart';
import '../widgets/sos.dart';
import 'home_shell.dart';

/// Navegação guiada no estilo dos apps de motorista: mapa em tela cheia que
/// acompanha e gira com a pessoa, faixa com a próxima manobra no topo e
/// resumo do trajeto embaixo. Fala as instruções, avisa sobre os trechos de
/// atenção e bloqueio antes de a pessoa chegar a eles e refaz a rota sozinha
/// quando ela sai do caminho.
class ActiveNavigationScreen extends StatefulWidget {
  const ActiveNavigationScreen({
    super.key,
    required this.route,
    required this.destinationName,
    this.alternatives = const [],
  });

  final AccessibleRoute route;
  final String destinationName;
  final List<AccessibleRoute> alternatives;

  @override
  State<ActiveNavigationScreen> createState() => _ActiveNavigationScreenState();
}

class _ActiveNavigationScreenState extends State<ActiveNavigationScreen> {
  /// Distância de antecedência dos alertas de obstáculo.
  static const alertAhead = 150.0;

  /// Distância para anunciar a próxima manobra.
  static const turnAhead = 35.0;

  /// Afastamento da linha que caracteriza saída da rota.
  static const offRouteMeters = 40.0;

  /// Leituras seguidas fora da rota antes de refazer (evita recalcular por
  /// um salto do GPS).
  static const offRouteFixes = 2;

  /// Intervalo mínimo entre dois recálculos automáticos.
  static const autoRecalcEvery = Duration(seconds: 20);

  /// Zoom mais próximo durante a navegação.
  static const navZoom = 18.5;

  final _map = MapController();
  final _service = RouteService();
  late AccessibleRoute _route = widget.route;

  StreamSubscription<Position>? _gps;
  Timer? _simulation;
  LatLng? _me;
  double? _accuracy;
  double? _heading;
  double _along = 0;
  bool _offRoute = false;
  int _offFixes = 0;
  DateTime? _lastAutoRecalc;
  bool _arrived = false;
  bool _recalculating = false;
  bool _followMap = true;
  bool _showDetails = false;
  double _mapHeight = 600;
  final _topKey = GlobalKey();
  final _panelKey = GlobalKey();
  RouteHazard? _decision;
  final _announcedSteps = <int>{};
  final _announcedHazards = <int>{};

  AppState get _state => AppState.instance;

  @override
  void initState() {
    super.initState();
    _heading = _routeHeading();
    StreetData.instance.ensure(_sample(_route.points));
    _startGps();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _announceStart();
      _follow();
    });
  }

  @override
  void dispose() {
    _gps?.cancel();
    _simulation?.cancel();
    FeedbackService.instance.stop();
    unawaited(ScreenAwake.off());
    super.dispose();
  }

  /// Um ponto a cada ~300 m, para buscar as faixas de pedestres da rota.
  static List<LatLng> _sample(List<LatLng> line) {
    if (line.length < 2) return line;
    final cum = Geo.cumulative(line);
    return [
      for (var d = 0.0; d < cum.last; d += 300) Geo.pointAt(line, cum, d),
      line.last,
    ];
  }

  Future<void> _startGps() async {
    final error = await LocationService.ensurePermission();
    if (error != null) {
      if (mounted) {
        _state.announce(
          '$error Use o modo demonstração para simular o trajeto.',
        );
      }
      return;
    }
    unawaited(ScreenAwake.on());
    _gps = LocationService.follow(
      distanceFilter: 3,
      background: 'Navegando. Os alertas continuam com a tela apagada.',
    ).listen(_onPosition, onError: (_) {});
  }

  void _announceStart() {
    final first = _route.steps.isEmpty ? null : _route.steps.first;
    _state.announce(
      'Navegação iniciada até ${widget.destinationName}. '
      '${_route.metrics.replaceAll('•', ',')}. '
      '${first?.instruction ?? ''}. '
      '${_route.hazards.isEmpty ? 'Nenhum obstáculo registrado no caminho.' : 'Vou avisar com antecedência sobre ${_route.hazards.length} ponto(s) de atenção.'}',
    );
    _announcedSteps.add(0);
  }

  /// Direção da rota no ponto em que a pessoa está.
  double? _routeHeading() {
    final a = Geo.pointAt(_route.points, _route.cumulative, _along);
    final b = Geo.pointAt(_route.points, _route.cumulative, _along + 12);
    return Geo.meters(a, b) < 1 ? null : Geo.bearing(a, b);
  }

  void _onPosition(Position p) {
    if (!mounted || _simulation != null) return;
    final pos = LatLng(p.latitude, p.longitude);
    final proj = Geo.project(pos, _route.points, _route.cumulative);
    final wasOff = _offRoute;
    final gpsHeading = NearbyService.heading(
      current: pos,
      previous: _me,
      gpsHeading: p.heading,
      speed: p.speed,
    );
    setState(() {
      _me = pos;
      _accuracy = p.accuracy;
      _offRoute = proj.distance > offRouteMeters;
      _offFixes = _offRoute ? _offFixes + 1 : 0;
      if (!_offRoute) _along = proj.along;
      _heading = (_offRoute ? gpsHeading : _routeHeading()) ?? _heading;
    });
    if (_offRoute && !wasOff) {
      _state.announce(
        'Você saiu da rota. Vou calcular um novo caminho.',
        tone: AlertTone.warning,
      );
    }
    _follow();
    _maybeAutoRecalculate();
    _evaluate();
  }

  /// Fora da rota por algumas leituras: refaz sem pedir nenhum toque.
  void _maybeAutoRecalculate() {
    if (!_offRoute || _arrived || _recalculating) return;
    if (_offFixes < offRouteFixes) return;
    final last = _lastAutoRecalc;
    if (last != null && DateTime.now().difference(last) < autoRecalcEvery) {
      return;
    }
    _lastAutoRecalc = DateTime.now();
    unawaited(_recalculate(avoid: false, auto: true));
  }

  void _follow() {
    if (!_followMap) return;
    final target = _me ?? Geo.pointAt(_route.points, _route.cumulative, _along);
    final heading = _heading;
    try {
      _map.rotate(_state.navHeadingUp && heading != null ? -heading : 0);
      _map.move(target, navZoom, offset: Offset(0, _personOffset()));
    } catch (_) {}
  }

  /// A pessoa fica no terço de baixo da parte do mapa que aparece entre a
  /// faixa do topo e o painel de baixo, para ver mais do que vem à frente
  /// (como nos apps de motorista).
  double _personOffset() {
    double heightOf(GlobalKey key) {
      final box = key.currentContext?.findRenderObject();
      return box is RenderBox && box.hasSize ? box.size.height : 0;
    }

    final top = heightOf(_topKey) + MediaQuery.paddingOf(context).top;
    final bottom = _mapHeight - heightOf(_panelKey);
    if (bottom - top < 120) return 0;
    final y = top + (bottom - top) * .68;
    return y - _mapHeight / 2;
  }

  void _toggleOrientation() {
    _state.setNavHeadingUp(!_state.navHeadingUp);
    setState(() => _followMap = true);
    _follow();
  }

  /// Decide o que anunciar a partir da posição atual na rota.
  void _evaluate() {
    if (_arrived) return;
    if (_along >= _route.distance - 15) {
      setState(() => _arrived = true);
      _simulation?.cancel();
      _simulation = null;
      _state.announce(
        'Você chegou a ${widget.destinationName}. Trajeto concluído.',
        tone: AlertTone.success,
      );
      return;
    }

    for (final (i, hazard) in _route.hazards.indexed) {
      if (_announcedHazards.contains(i)) continue;
      final ahead = hazard.start - _along;
      if (ahead <= alertAhead && hazard.end >= _along) {
        _announcedHazards.add(i);
        final needsDecision =
            hazard.level == IndicatorLevel.blocked ||
            (hazard.level == IndicatorLevel.caution &&
                _state.profile.avoidBlocked &&
                hazard.level != hazard.baseLevel);
        final ask = needsDecision
            ? ' Deseja continuar ou buscar rota alternativa?'
            : '';
        _state.announce(
          '${hazard.spokenAlert(ahead.clamp(0, alertAhead))}$ask',
          tone: hazard.level == IndicatorLevel.blocked
              ? AlertTone.danger
              : AlertTone.warning,
        );
        if (needsDecision) setState(() => _decision = hazard);
        return; // Um aviso por vez para não sobrepor a fala.
      }
    }

    final next = _nextStepIndex;
    if (next != null && !_announcedSteps.contains(next)) {
      final step = _route.steps[next];
      final ahead = step.along - _along;
      if (ahead <= turnAhead) {
        _announcedSteps.add(next);
        _state.announce(
          'Em ${Geo.spokenDistance(ahead.clamp(0, turnAhead))}: ${step.instruction}.',
        );
      }
    }
  }

  int? get _nextStepIndex {
    for (final (i, s) in _route.steps.indexed) {
      if (s.along > _along + 2) return i;
    }
    return null;
  }

  RoutePiece? _pieceAt(double along) {
    for (final p in _route.pieces) {
      if (p.start <= along && p.end > along) return p;
    }
    return _route.pieces.isEmpty ? null : _route.pieces.last;
  }

  RoutePiece? get _nextPiece {
    final current = _pieceAt(_along);
    if (current == null) return null;
    final i = _route.pieces.indexOf(current);
    return i + 1 < _route.pieces.length ? _route.pieces[i + 1] : null;
  }

  Future<void> _recalculate({bool avoid = true, bool auto = false}) async {
    final from = _me ?? Geo.pointAt(_route.points, _route.cumulative, _along);
    setState(() => _recalculating = true);
    try {
      final (reports, segments) = _state.firebaseReady
          ? await RegionFeed.instance.between(from, _route.points.last)
          : (const <Never>[], const <Never>[]);
      final plans = await _service.plan(
        from: from,
        to: _route.points.last,
        reports: reports,
        segments: segments,
        profile: _state.profile,
      );
      if (!mounted) return;
      final best = plans.first;
      final improved = best.blockedCount < _remainingBlocked;
      setState(() {
        _route = best;
        _along = 0;
        _offRoute = false;
        _offFixes = 0;
        _decision = null;
        _announcedHazards.clear();
        _announcedSteps
          ..clear()
          ..add(0);
        _heading = _routeHeading() ?? _heading;
      });
      StreetData.instance.ensure(_sample(best.points));
      final first = best.steps.isEmpty ? '' : best.steps.first.instruction;
      _state.announce(
        auto
            ? 'Rota refeita: ${best.metrics.replaceAll('•', ',')}. $first.'
            : avoid && !improved && best.blockedCount > 0
            ? 'Não encontrei rota sem bloqueios. A melhor opção tem '
                  '${best.metrics.replaceAll('•', ',')}. Considere pedir um guia.'
            : 'Nova rota calculada: ${best.metrics.replaceAll('•', ',')}. '
                  '$first.',
        tone: auto || improved || best.blockedCount == 0
            ? AlertTone.success
            : AlertTone.warning,
      );
      _follow();
    } on RouteException catch (e) {
      _state.announce(
        auto ? 'Não consegui refazer a rota agora. ${e.message}' : e.message,
        tone: AlertTone.warning,
      );
    } finally {
      if (mounted) setState(() => _recalculating = false);
    }
  }

  int get _remainingBlocked => _route.hazards
      .where((h) => h.level == IndicatorLevel.blocked && h.end >= _along)
      .length;

  void _toggleSimulation() {
    if (_simulation != null) {
      _simulation!.cancel();
      setState(() => _simulation = null);
      return;
    }
    if (_arrived) {
      setState(() {
        _arrived = false;
        _along = 0;
        _announcedHazards.clear();
        _announcedSteps
          ..clear()
          ..add(0);
      });
    }
    setState(() {
      _followMap = true;
      _simulation = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || _decision != null) return;
        setState(() {
          _along = (_along + 9).clamp(0, _route.distance);
          _me = Geo.pointAt(_route.points, _route.cumulative, _along);
          _accuracy = null;
          _heading = _routeHeading() ?? _heading;
          _offRoute = false;
          _offFixes = 0;
        });
        _follow();
        _evaluate();
      });
    });
  }

  void _repeat() {
    final next = _nextStepIndex;
    final step = next == null ? null : _route.steps[next];
    final ahead = step == null ? 0.0 : step.along - _along;
    final piece = _pieceAt(_along);
    final hazard = _route.hazards
        .where((h) => h.end >= _along)
        .cast<RouteHazard?>()
        .firstWhere((_) => true, orElse: () => null);
    _state.announce(
      [
        if (step != null)
          'Em ${Geo.spokenDistance(ahead)}: ${step.instruction}.',
        if (piece != null)
          'Trecho atual ${piece.level.label.toLowerCase()}: ${piece.description}',
        if (hazard != null && hazard.start > _along)
          'Próximo alerta em ${Geo.spokenDistance(hazard.start - _along)}: ${hazard.reason}.',
        'Faltam ${Geo.spokenDistance(_route.distance - _along)}.',
      ].join(' '),
    );
  }

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final next = _nextStepIndex;
    final step = next == null ? null : _route.steps[next];
    final ahead = step == null ? 0.0 : (step.along - _along).clamp(0.0, 1e6);
    final piece = _pieceAt(_along);
    final nextPiece = _nextPiece;
    final remaining = (_route.distance - _along).clamp(0.0, 1e6);
    final remainingTime = _route.distance == 0
        ? 0.0
        : _route.duration * remaining / _route.distance;
    final eta = DateTime.now().add(Duration(seconds: remainingTime.round()));

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, box) {
                _mapHeight = box.maxHeight;
                return _buildMap(context);
              },
            ),
          ),

          // Faixa de instrução e avisos no topo.
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _InstructionBanner(
                    key: _topKey,
                    arrived: _arrived,
                    destination: widget.destinationName,
                    icon: step?.icon ?? Icons.straight_rounded,
                    distance: ahead,
                    instruction: step?.instruction ?? 'Siga em frente',
                  ),
                  if (_offRoute || _recalculating) ...[
                    const SizedBox(height: 8),
                    _Banner(
                      color: Theme.of(context).colorScheme.errorContainer,
                      onColor: Theme.of(context).colorScheme.onErrorContainer,
                      icon: Icons.wrong_location_rounded,
                      text: _recalculating
                          ? 'Calculando um novo caminho...'
                          : 'Você saiu da rota planejada.',
                      action: 'Recalcular',
                      onAction: _recalculating ? null : () => _recalculate(),
                    ),
                  ],
                  const SizedBox(height: 10),
                  // Botões do mapa: orientação e voltar a seguir.
                  Align(
                    alignment: Alignment.centerRight,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // SOS fixo: durante a navegação o botão flutuante poderia ficar
                        // atrás do painel ou da faixa com o texto ampliado.
                        _SosButton(onPressed: () => showSosSheet(context)),
                        const SizedBox(height: 10),
                        ListenableBuilder(
                          listenable: _state,
                          builder: (context, _) => _MapButton(
                            tooltip: _state.navHeadingUp
                                ? 'Mapa gira com a sua direção. Tocar deixa o norte para cima'
                                : 'Norte para cima. Tocar faz o mapa girar com a sua direção',
                            icon: _state.navHeadingUp
                                ? Icons.navigation_rounded
                                : Icons.explore_rounded,
                            label: _state.navHeadingUp ? 'Direção' : 'Norte',
                            onPressed: _toggleOrientation,
                          ),
                        ),
                        if (!_followMap) ...[
                          const SizedBox(height: 10),
                          _MapButton(
                            tooltip: 'Voltar a seguir minha posição',
                            icon: Icons.my_location_rounded,
                            label: 'Seguir',
                            onPressed: () {
                              setState(() => _followMap = true);
                              _follow();
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_decision != null) ...[
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * .4,
                      ),
                      child: SingleChildScrollView(
                        child: _DecisionCard(
                          hazard: _decision!,
                          metersAhead: (_decision!.start - _along).clamp(
                            0,
                            1e6,
                          ),
                          busy: _recalculating,
                          onContinue: () {
                            setState(() => _decision = null);
                            _state.announce(
                              'Continuando pela rota atual. Siga com atenção.',
                            );
                          },
                          onAlternative: () => _recalculate(),
                          onGuide: () {
                            Navigator.of(context).pop();
                            homeTab.value = 1;
                          },
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Resumo e ações embaixo.
          Align(
            alignment: Alignment.bottomCenter,
            child: _SummaryPanel(
              key: _panelKey,
              arrived: _arrived,
              remainingTime: Geo.formatDuration(remainingTime),
              remainingDistance: Geo.formatDistance(remaining),
              eta: _clock(eta),
              piece: piece,
              nextPiece: nextPiece,
              nextPieceIn: nextPiece == null
                  ? 0
                  : (nextPiece.start - _along).clamp(0, 1e6),
              expanded: _showDetails,
              onExpand: () {
                setState(() => _showDetails = !_showDetails);
                WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
              },
              recalculating: _recalculating,
              simulating: _simulation != null,
              onClose: () => Navigator.of(context).pop(),
              onRepeat: _repeat,
              onAlternative: () => _recalculate(),
              onGuide: () {
                Navigator.of(context).pop();
                homeTab.value = 1;
              },
              onSimulate: _toggleSimulation,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMap(BuildContext context) {
    final me = _me;
    return Semantics(
      label:
          'Mapa da navegação. A linha mostra o caminho que falta; '
          'o trecho percorrido fica cinza.',
      child: FlutterMap(
        mapController: _map,
        options: MapOptions(
          initialCenter: _route.points.first,
          initialZoom: navZoom,
          onMapReady: _follow,
          onPositionChanged: (_, hasGesture) {
            if (hasGesture && _followMap) {
              setState(() => _followMap = false);
            }
          },
        ),
        children: [
          osmTiles(),
          RouteLayer(route: _route, progress: _along),
          CrossingsLayer(along: _route.points, minZoom: 16),
          if (me != null && (_accuracy ?? 0) > 0)
            AccuracyLayer(center: me, meters: _accuracy!),
          MarkerLayer(
            markers: [
              for (final h in _route.hazards)
                if (h.end >= _along)
                  Marker(
                    point: h.point,
                    width: 40,
                    height: 40,
                    rotate: true,
                    child: WarningPin(level: h.level, label: h.reason),
                  ),
              Marker(
                point: _route.points.last,
                width: 48,
                height: 48,
                rotate: true,
                alignment: Alignment.topCenter,
                child: Semantics(
                  label: 'Destino: ${widget.destinationName}',
                  child: Icon(
                    Icons.location_on_rounded,
                    size: 48,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
              if (me != null)
                Marker(
                  point: me,
                  width: 40,
                  height: 40,
                  child: UserHeadingMarker(heading: _heading),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Faixa do topo: a próxima manobra com seta, distância e rua.
class _InstructionBanner extends StatelessWidget {
  const _InstructionBanner({
    super.key,
    required this.arrived,
    required this.destination,
    required this.icon,
    required this.distance,
    required this.instruction,
  });

  final bool arrived;
  final String destination;
  final IconData icon;
  final double distance;
  final String instruction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = context.gradients.onStrong;
    final head = arrived ? 'Chegada' : Geo.formatDistance(distance);
    final text = arrived ? 'Você chegou a $destination' : instruction;
    return Semantics(
      container: true,
      header: true,
      label: arrived ? text : 'Em ${Geo.spokenDistance(distance)}: $text',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
        decoration: BoxDecoration(
          gradient: context.gradients.strong,
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [
            BoxShadow(color: Color(0x55000000), blurRadius: 12),
          ],
        ),
        child: Row(
          children: [
            Icon(arrived ? Icons.flag_rounded : icon, size: 64, color: on),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    head,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: on,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: on,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Botão de emergência, sempre visível na navegação.
class _SosButton extends StatelessWidget {
  const _SosButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'SOS: ligar para emergência ou avisar contatos',
      excludeSemantics: true,
      child: Material(
        color: const Color(0xFFB91C1C),
        shape: const StadiumBorder(),
        elevation: 4,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onPressed,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.call_rounded, color: Colors.white, size: 22),
                SizedBox(width: 6),
                Text(
                  'SOS',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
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

/// Botão redondo sobre o mapa, com rótulo curto embaixo.
class _MapButton extends StatelessWidget {
  const _MapButton({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: scheme.surface,
          shape: const StadiumBorder(),
          elevation: 4,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 28, color: scheme.primary),
                  Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Painel de baixo: tempo restante, distância e chegada em letras grandes,
/// com as ações e, ao expandir, os trechos e os ajustes de voz e vibração.
class _SummaryPanel extends StatelessWidget {
  const _SummaryPanel({
    super.key,
    required this.arrived,
    required this.remainingTime,
    required this.remainingDistance,
    required this.eta,
    required this.piece,
    required this.nextPiece,
    required this.nextPieceIn,
    required this.expanded,
    required this.onExpand,
    required this.recalculating,
    required this.simulating,
    required this.onClose,
    required this.onRepeat,
    required this.onAlternative,
    required this.onGuide,
    required this.onSimulate,
  });

  final bool arrived;
  final String remainingTime;
  final String remainingDistance;
  final String eta;
  final RoutePiece? piece;
  final RoutePiece? nextPiece;
  final double nextPieceIn;
  final bool expanded;
  final VoidCallback onExpand;
  final bool recalculating;
  final bool simulating;
  final VoidCallback onClose;
  final VoidCallback onRepeat;
  final VoidCallback onAlternative;
  final VoidCallback onGuide;
  final VoidCallback onSimulate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = AppState.instance;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * (expanded ? .62 : .42),
      ),
      child: Material(
        color: scheme.surface,
        elevation: 12,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton.filledTonal(
                      tooltip: 'Encerrar navegação',
                      iconSize: 28,
                      onPressed: onClose,
                      icon: const Icon(Icons.close_rounded),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Semantics(
                        label: arrived
                            ? 'Destino alcançado'
                            : 'Faltam $remainingTime, $remainingDistance. '
                                  'Chegada prevista às $eta',
                        excludeSemantics: true,
                        child: arrived
                            ? Text(
                                'Destino alcançado',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w900,
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    remainingTime,
                                    style: theme.textTheme.headlineMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w900,
                                          color: scheme.primary,
                                        ),
                                  ),
                                  Text(
                                    '$remainingDistance • chegada $eta',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: expanded ? 'Menos opções' : 'Mais opções',
                      iconSize: 28,
                      onPressed: onExpand,
                      icon: Icon(
                        expanded
                            ? Icons.expand_more_rounded
                            : Icons.expand_less_rounded,
                      ),
                    ),
                  ],
                ),
                if (piece != null) ...[
                  const SizedBox(height: 10),
                  _PieceRow(label: 'Trecho atual', piece: piece!),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onGuide,
                        icon: const Icon(Icons.diversity_3_rounded),
                        label: const Text('Pedir guia'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: onRepeat,
                        icon: const Icon(Icons.replay_rounded),
                        label: const Text('Repetir'),
                      ),
                    ),
                  ],
                ),
                if (expanded) ...[
                  if (nextPiece != null) ...[
                    const SizedBox(height: 10),
                    _PieceRow(
                      label:
                          'Próximo trecho (em ${Geo.formatDistance(nextPieceIn)})',
                      piece: nextPiece!,
                    ),
                  ],
                  const SizedBox(height: 10),
                  ListenableBuilder(
                    listenable: state,
                    builder: (context, _) {
                      final f = state.profile.feedback;
                      return Row(
                        children: [
                          Expanded(
                            child: ToggleTile(
                              icon: f.voice
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_off_rounded,
                              label: f.voice ? 'Voz ativa' : 'Voz pausada',
                              active: f.voice,
                              onTap: () => state.toggleFeedback(voice: true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ToggleTile(
                              icon: Icons.vibration_rounded,
                              label: f.vibration ? 'Vibração' : 'Sem vibração',
                              active: f.vibration,
                              onTap: () =>
                                  state.toggleFeedback(vibration: true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ToggleTile(
                              icon: Icons.notifications_active_rounded,
                              label: f.sounds ? 'Sons' : 'Sem sons',
                              active: f.sounds,
                              onTap: () => state.toggleFeedback(sounds: true),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: recalculating ? null : onAlternative,
                    icon: const Icon(Icons.alt_route_rounded),
                    label: Text(
                      recalculating
                          ? 'Calculando...'
                          : 'Buscar rota alternativa',
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: onSimulate,
                    icon: Icon(
                      simulating
                          ? Icons.pause_circle_outline_rounded
                          : Icons.play_circle_outline_rounded,
                    ),
                    label: Text(
                      simulating
                          ? 'Pausar simulação'
                          : 'Modo demonstração: simular caminhada',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PieceRow extends StatelessWidget {
  const _PieceRow({required this.label, required this.piece});

  final String label;
  final RoutePiece piece;

  @override
  Widget build(BuildContext context) {
    return LevelCard(
      level: piece.level,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${piece.title} • ${piece.description}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IndicatorBadge(level: piece.level, solid: true),
        ],
      ),
    );
  }
}

class _DecisionCard extends StatelessWidget {
  const _DecisionCard({
    required this.hazard,
    required this.metersAhead,
    required this.busy,
    required this.onContinue,
    required this.onAlternative,
    required this.onGuide,
  });

  final RouteHazard hazard;
  final double metersAhead;
  final bool busy;
  final VoidCallback onContinue;
  final VoidCallback onAlternative;
  final VoidCallback onGuide;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: LevelCard(
        level: hazard.level,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(hazard.level.icon, size: 30),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Em ${Geo.formatDistance(metersAhead)}: ${hazard.reason}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: hazard.level.onContainer(context),
                    ),
                  ),
                ),
              ],
            ),
            if (hazard.personalNote != null) ...[
              const SizedBox(height: 6),
              Text(hazard.personalNote!),
            ],
            const SizedBox(height: 6),
            const Text('Deseja continuar ou buscar uma rota alternativa?'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: busy ? null : onAlternative,
                  child: Text(busy ? 'Calculando...' : 'Rota alternativa'),
                ),
                OutlinedButton(
                  onPressed: onContinue,
                  child: const Text('Continuar'),
                ),
                OutlinedButton(
                  onPressed: onGuide,
                  child: const Text('Pedir guia'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.color,
    required this.onColor,
    required this.icon,
    required this.text,
    required this.action,
    required this.onAction,
  });

  final Color color;
  final Color onColor;
  final IconData icon;
  final String text;
  final String action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, color: onColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(color: onColor, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(foregroundColor: onColor),
                child: Text(action),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
