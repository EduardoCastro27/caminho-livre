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
import '../services/screen_awake.dart';
import '../services/route_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/map_layers.dart';
import '../widgets/sos.dart';
import 'home_shell.dart';

/// Navegação guiada: acompanha o GPS, fala as instruções e avisa sobre os
/// trechos de atenção e bloqueio antes de a pessoa chegar a eles.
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

  final _map = MapController();
  final _service = RouteService();
  late AccessibleRoute _route = widget.route;

  StreamSubscription<Position>? _gps;
  Timer? _simulation;
  LatLng? _me;
  double _along = 0;
  bool _offRoute = false;
  bool _arrived = false;
  bool _recalculating = false;
  bool _followMap = true;
  RouteHazard? _decision;
  final _announcedSteps = <int>{};
  final _announcedHazards = <int>{};

  AppState get _state => AppState.instance;

  @override
  void initState() {
    super.initState();
    _startGps();
    WidgetsBinding.instance.addPostFrameCallback((_) => _announceStart());
  }

  @override
  void dispose() {
    _gps?.cancel();
    _simulation?.cancel();
    FeedbackService.instance.stop();
    unawaited(ScreenAwake.off());
    super.dispose();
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
    _gps =
        LocationService.follow(
          distanceFilter: 3,
          background: 'Navegando. Os alertas continuam com a tela apagada.',
        ).listen(
          (p) => _onPosition(LatLng(p.latitude, p.longitude)),
          onError: (_) {},
        );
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

  void _onPosition(LatLng pos) {
    if (!mounted || _simulation != null) return;
    final proj = Geo.project(pos, _route.points, _route.cumulative);
    setState(() {
      _me = pos;
      final wasOff = _offRoute;
      _offRoute = proj.distance > offRouteMeters;
      if (_offRoute && !wasOff) {
        _state.announce(
          'Você saiu da rota planejada. Toque em recalcular para uma nova rota.',
          tone: AlertTone.warning,
        );
      }
      if (!_offRoute) _along = proj.along;
    });
    _follow();
    _evaluate();
  }

  void _follow() {
    if (!_followMap) return;
    final target = _me ?? Geo.pointAt(_route.points, _route.cumulative, _along);
    try {
      _map.move(target, 18);
    } catch (_) {}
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

  Future<void> _recalculate({bool avoid = true}) async {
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
        _decision = null;
        _announcedHazards.clear();
        _announcedSteps
          ..clear()
          ..add(0);
      });
      _state.announce(
        avoid && !improved && best.blockedCount > 0
            ? 'Não encontrei rota sem bloqueios. A melhor opção tem '
                  '${best.metrics.replaceAll('•', ',')}. Considere pedir um guia.'
            : 'Nova rota calculada: ${best.metrics.replaceAll('•', ',')}. '
                  '${best.steps.isEmpty ? '' : best.steps.first.instruction}.',
        tone: improved || best.blockedCount == 0
            ? AlertTone.success
            : AlertTone.warning,
      );
      _follow();
    } on RouteException catch (e) {
      _state.announce(e.message, tone: AlertTone.warning);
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
      _simulation = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || _decision != null) return;
        setState(() {
          _along = (_along + 9).clamp(0, _route.distance);
          _me = Geo.pointAt(_route.points, _route.cumulative, _along);
          _offRoute = false;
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final next = _nextStepIndex;
    final step = next == null ? null : _route.steps[next];
    final ahead = step == null ? 0.0 : (step.along - _along).clamp(0.0, 1e6);
    final piece = _pieceAt(_along);
    final nextPiece = _nextPiece;
    final remaining = (_route.distance - _along).clamp(0.0, 1e6);
    final remainingTime = _route.distance == 0
        ? 0.0
        : _route.duration * remaining / _route.distance;
    final f = _state.profile.feedback;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Encerrar navegação',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Semantics(
          liveRegion: true,
          child: Text(
            _arrived
                ? 'Destino alcançado'
                : 'Faltam ${Geo.formatDistance(remaining)} • '
                      '${Geo.formatDuration(remainingTime)}',
          ),
        ),
        actions: const [ContrastButton()],
      ),
      body: Stack(
        children: [
          ListenableBuilder(
            listenable: _state,
            builder: (context, _) => PageBody(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 140),
              children: [
                // Estado dos feedbacks assistivos
                Row(
                  children: [
                    Expanded(
                      child: ToggleTile(
                        icon: f.voice
                            ? Icons.volume_up_rounded
                            : Icons.volume_off_rounded,
                        label: f.voice ? 'Voz ativa' : 'Voz pausada',
                        active: f.voice,
                        onTap: () => _state.toggleFeedback(voice: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ToggleTile(
                        icon: Icons.vibration_rounded,
                        label: f.vibration ? 'Vibração' : 'Sem vibração',
                        active: f.vibration,
                        onTap: () => _state.toggleFeedback(vibration: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ToggleTile(
                        icon: Icons.notifications_active_rounded,
                        label: f.sounds ? 'Sons' : 'Sem sons',
                        active: f.sounds,
                        onTap: () => _state.toggleFeedback(sounds: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (_offRoute)
                  _Banner(
                    color: scheme.errorContainer,
                    onColor: scheme.onErrorContainer,
                    icon: Icons.wrong_location_rounded,
                    text: 'Você saiu da rota planejada.',
                    action: 'Recalcular',
                    onAction: _recalculating ? null : () => _recalculate(),
                  ),

                if (_decision != null) ...[
                  _DecisionCard(
                    hazard: _decision!,
                    metersAhead: (_decision!.start - _along).clamp(0, 1e6),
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
                  const SizedBox(height: 12),
                ],

                // Instrução principal
                Semantics(
                  container: true,
                  liveRegion: true,
                  label: _arrived
                      ? 'Você chegou a ${widget.destinationName}'
                      : 'Em ${Geo.formatDistance(ahead)}: ${step?.instruction ?? 'siga em frente'}',
                  excludeSemantics: true,
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: context.gradients.strong,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _arrived
                              ? Icons.flag_rounded
                              : step?.icon ?? Icons.straight_rounded,
                          size: 72,
                          color: context.gradients.onStrong,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _arrived
                                    ? 'Chegada'
                                    : 'Em ${Geo.formatDistance(ahead)}',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: context.gradients.onStrong,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _arrived
                                    ? 'Você chegou a ${widget.destinationName}'
                                    : step?.instruction ?? 'Siga em frente',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  color: context.gradients.onStrong,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                if (piece != null)
                  _PieceRow(label: 'Trecho atual', piece: piece),
                if (nextPiece != null) ...[
                  const SizedBox(height: 8),
                  _PieceRow(
                    label:
                        'Próximo trecho (em ${Geo.formatDistance((nextPiece.start - _along).clamp(0, 1e6))})',
                    piece: nextPiece,
                  ),
                ],
                const SizedBox(height: 12),

                // Mapa de acompanhamento
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: SizedBox(
                    height: 240,
                    child: Stack(
                      children: [
                        FlutterMap(
                          mapController: _map,
                          options: MapOptions(
                            initialCenter: _route.points.first,
                            initialZoom: 17,
                            onPositionChanged: (_, hasGesture) {
                              if (hasGesture && _followMap) {
                                setState(() => _followMap = false);
                              }
                            },
                          ),
                          children: [
                            osmTiles(),
                            RouteLayer(route: _route),
                            MarkerLayer(
                              markers: [
                                for (final h in _route.hazards)
                                  Marker(
                                    point: h.point,
                                    width: 40,
                                    height: 40,
                                    child: LevelPin(
                                      level: h.level,
                                      label: h.reason,
                                    ),
                                  ),
                                if (_me != null)
                                  Marker(
                                    point: _me!,
                                    width: 26,
                                    height: 26,
                                    child: const UserLocationMarker(),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        if (!_followMap)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: FloatingActionButton.small(
                              heroTag: 'nav-follow',
                              tooltip: 'Voltar a seguir minha posição',
                              onPressed: () {
                                setState(() => _followMap = true);
                                _follow();
                              },
                              child: const Icon(Icons.my_location_rounded),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _recalculating ? null : () => _recalculate(),
                  icon: const Icon(Icons.alt_route_rounded),
                  label: Text(
                    _recalculating
                        ? 'Calculando...'
                        : 'Buscar rota alternativa',
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _toggleSimulation,
                  icon: Icon(
                    _simulation == null
                        ? Icons.play_circle_outline_rounded
                        : Icons.pause_circle_outline_rounded,
                  ),
                  label: Text(
                    _simulation == null
                        ? 'Modo demonstração: simular caminhada'
                        : 'Pausar simulação',
                  ),
                ),
              ],
            ),
          ),
          const SosBubble(verticalFraction: .74),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    homeTab.value = 1;
                  },
                  icon: const Icon(Icons.diversity_3_rounded),
                  label: const Text('Pedir guia'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _repeat,
                  icon: const Icon(Icons.replay_rounded),
                  label: const Text('Repetir'),
                ),
              ),
            ],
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
