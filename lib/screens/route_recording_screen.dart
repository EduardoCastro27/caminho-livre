import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../services/feedback_service.dart';
import '../data/queries.dart';
import '../services/duplicate_service.dart';
import '../services/geo.dart';
import '../services/location_service.dart';
import '../services/screen_awake.dart';
import '../services/voice_input_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/contribution.dart';
import '../widgets/map_layers.dart';
import 'contribution_details_screen.dart';

enum _Phase { idle, recording, paused, review }

/// Grava um trecho difícil caminhando. Durante o percurso só há botões grandes
/// (ou comandos de voz): os detalhes são preenchidos depois, com calma.
class RouteRecordingScreen extends StatefulWidget {
  const RouteRecordingScreen({super.key});

  @override
  State<RouteRecordingScreen> createState() => _RouteRecordingScreenState();
}

class _RouteRecordingScreenState extends State<RouteRecordingScreen> {
  /// Distância mínima entre dois pontos gravados: equilibra precisão,
  /// bateria e uso do GPS.
  static const _stepMeters = 4.0;

  /// Leituras com precisão pior que isto são descartadas.
  static const _maxAccuracy = 30.0;

  /// A cada quantos metros a pessoa recebe um aviso de progresso.
  static const _milestone = 50.0;

  final _map = MapController();
  final List<LatLng> _points = [];
  final _clock = Stopwatch();
  StreamSubscription<Position>? _gps;
  Timer? _ticker;

  _Phase _phase = _Phase.idle;
  bool _starting = false;
  double _length = 0;
  double _nextMilestone = _milestone;

  bool _voiceAvailable = false;
  bool _listening = false;
  bool _handsFree = false;
  String _heard = '';

  AppState get _state => AppState.instance;

  @override
  void initState() {
    super.initState();
    VoiceInput.instance.init().then((ok) {
      if (mounted) setState(() => _voiceAvailable = ok);
    });
  }

  @override
  void dispose() {
    _handsFree = false;
    _gps?.cancel();
    unawaited(ScreenAwake.off());
    _ticker?.cancel();
    unawaited(VoiceInput.instance.stop());
    super.dispose();
  }

  // ------------------------------------------------------------- gravação

  Future<void> _start() async {
    if (_starting) return;
    setState(() => _starting = true);
    final result = await LocationService.current();
    if (!mounted) return;
    setState(() => _starting = false);
    final first = result.latLng;
    if (first == null) {
      _state.announce(
        result.error ?? 'Não foi possível obter sua posição.',
        tone: AlertTone.warning,
      );
      return;
    }
    setState(() {
      _points
        ..clear()
        ..add(first);
      _length = 0;
      _nextMilestone = _milestone;
      _phase = _Phase.recording;
    });
    _clock
      ..reset()
      ..start();
    _listen();
    _safeMove(first);
    _state.announce(
      'Gravação iniciada. Caminhe até o fim do trecho e toque em Finalizar.',
      tone: AlertTone.success,
    );
  }

  /// Liga o GPS somente enquanto a gravação está ativa.
  void _listen() {
    unawaited(ScreenAwake.on());
    _gps?.cancel();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _gps = LocationService.follow(
      distanceFilter: _stepMeters.round(),
      background: 'Gravando o trecho. Toque para voltar ao app.',
    ).listen(_onPosition, onError: (_) {});
  }

  void _onPosition(Position p) {
    if (!mounted || _phase != _Phase.recording) return;
    if (p.accuracy > _maxAccuracy) return;
    final next = LatLng(p.latitude, p.longitude);
    final step = _points.isEmpty ? 0.0 : Geo.meters(_points.last, next);
    if (_points.isNotEmpty && step < _stepMeters - 1) return;
    setState(() {
      _points.add(next);
      _length += step;
    });
    _safeMove(next);
    if (_length >= _nextMilestone) {
      final meters = (_length / 10).round() * 10;
      _nextMilestone += _milestone;
      _progress('Gravando: $meters metros.');
    }
  }

  /// Aviso discreto de que a gravação continua (voz, vibração e som, conforme
  /// as preferências), sem cobrir a tela com mensagens.
  void _progress(String message) {
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (view != null) {
      unawaited(
        SemanticsService.sendAnnouncement(view, message, TextDirection.ltr),
      );
    }
    unawaited(FeedbackService.instance.alert(message, _state.profile.feedback));
  }

  void _stopSensors() {
    unawaited(ScreenAwake.off());
    _gps?.cancel();
    _gps = null;
    _ticker?.cancel();
    _ticker = null;
    _clock.stop();
  }

  void _pause() {
    if (_phase != _Phase.recording) return;
    _stopSensors();
    setState(() => _phase = _Phase.paused);
    _state.announce(
      'Gravação pausada. A localização não está sendo registrada. '
      'Toque em Retomar quando quiser continuar.',
      tone: AlertTone.warning,
    );
  }

  Future<void> _resume() async {
    if (_phase != _Phase.paused && _phase != _Phase.review) return;
    final result = await LocationService.current();
    if (!mounted) return;
    final here = result.latLng;
    if (here != null && _points.isNotEmpty) {
      _length += Geo.meters(_points.last, here);
      _points.add(here);
    }
    setState(() => _phase = _Phase.recording);
    _clock.start();
    _listen();
    _state.announce('Gravação retomada.', tone: AlertTone.success);
  }

  void _finish() {
    if (_phase != _Phase.recording && _phase != _Phase.paused) return;
    if (_points.length < 2 || _length < 5) {
      _state.announce(
        'O trecho ainda está muito curto. Caminhe mais alguns metros antes '
        'de finalizar.',
        tone: AlertTone.warning,
      );
      return;
    }
    _stopSensors();
    setState(() => _phase = _Phase.review);
    _fit();
    _state.announce(
      'Gravação concluída: ${Geo.spokenDistance(_length)}. Confira o trecho '
      'no mapa e toque em Continuar para descrever.',
      tone: AlertTone.success,
    );
  }

  Future<void> _cancel({bool ask = true}) async {
    if (_phase == _Phase.idle) return;
    if (ask) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.delete_outline_rounded),
          title: const Text('Descartar este trecho?'),
          content: const Text(
            'O percurso gravado será apagado e nada será enviado. '
            'Você pode gravar de novo em seguida.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Continuar com ele'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Descartar'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    _stopSensors();
    setState(() {
      _phase = _Phase.idle;
      _points.clear();
      _length = 0;
    });
    _state.announce(
      'Trecho descartado. Nada foi enviado. Toque em Gravar trecho para '
      'começar de novo.',
    );
  }

  Future<void> _details() async {
    final choice = await askAboutDuplicates(
      context,
      Duplicates.forLine(_points, RegionFeed.instance.segments),
    );
    if (!mounted || choice == DuplicateChoice.cancel) return;
    if (choice == DuplicateChoice.confirmedExisting) {
      Navigator.of(context).pop();
      return;
    }
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ContributionDetailsScreen(line: List.of(_points)),
      ),
    );
    if (sent == true && mounted) Navigator.of(context).pop();
  }

  void _safeMove(LatLng p) {
    try {
      _map.move(p, _map.camera.zoom < 17 ? 18 : _map.camera.zoom);
    } catch (_) {}
  }

  void _fit() {
    final bounds = boundsOf(_points);
    if (bounds == null) return;
    try {
      _map.fitCamera(
        CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(48)),
      );
    } catch (_) {}
  }

  // --------------------------------------------------------- comandos de voz

  Future<void> _listenCommand() async {
    if (_listening) return;
    setState(() {
      _listening = true;
      _heard = '';
    });
    unawaited(FeedbackService.instance.vibrate(AlertTone.info));
    final text = await VoiceInput.instance.listenOnce(
      onPartial: (t) {
        if (mounted) setState(() => _heard = t);
      },
    );
    if (!mounted) return;
    setState(() => _listening = false);
    final command = parseRecordingCommand(text);
    if (command == null) {
      if (!_handsFree || (text ?? '').isNotEmpty) {
        _state.announce(
          'Não entendi. Diga: iniciar, pausar, continuar, finalizar ou '
          'cancelar.',
        );
      }
      return;
    }
    await _run(command);
  }

  Future<void> _run(RecordingCommand command) async {
    switch (command) {
      case RecordingCommand.start:
        if (_phase == _Phase.idle) {
          await _start();
        } else if (_phase == _Phase.paused) {
          await _resume();
        }
      case RecordingCommand.resume:
        if (_phase == _Phase.paused) await _resume();
      case RecordingCommand.pause:
        _pause();
      case RecordingCommand.finish:
        _finish();
      case RecordingCommand.cancel:
        // Pela voz não há diálogo: descarta e avisa como refazer.
        await _cancel(ask: false);
    }
  }

  Future<void> _toggleHandsFree(bool on) async {
    setState(() => _handsFree = on);
    if (!on) {
      await VoiceInput.instance.stop();
      return;
    }
    _state.announce(
      'Escuta contínua ligada. Diga iniciar, pausar, continuar, finalizar ou '
      'cancelar.',
    );
    // Espera a fala do aviso terminar para não ouvir a si mesmo.
    await Future<void>.delayed(const Duration(seconds: 4));
    while (mounted && _handsFree) {
      await _listenCommand();
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
  }

  // ------------------------------------------------------------------ tela

  String get _elapsed {
    final s = _clock.elapsed.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _phase == _Phase.idle,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _cancel();
        if (mounted && _phase == _Phase.idle) Navigator.of(this.context).pop();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Gravar trecho')),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: _phase == _Phase.idle ? _intro(context) : _mapView(),
              ),
              _controls(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _intro(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      children: [
        Text(
          'Grave caminhando, descreva depois',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 16),
        for (final (i, text) in const [
          'Vá até o começo do trecho difícil.',
          'Toque em "Gravar trecho" ou diga "iniciar gravação".',
          'Caminhe normalmente. Se precisar, pause.',
          'No fim, toque em "Finalizar". Os detalhes você preenche depois, '
              'com calma.',
        ].indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GradientAvatar(
                  radius: 18,
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      color: context.gradients.onStrong,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(text, style: theme.textTheme.titleMedium),
                  ),
                ),
              ],
            ),
          ),
        if (ScreenAwake.needed) ...[
          Card(
            color: theme.colorScheme.secondaryContainer,
            child: const ListTile(
              leading: Icon(Icons.phone_iphone_rounded),
              title: Text('Mantenha o app aberto'),
              subtitle: Text(
                'No navegador (como no iPhone), a gravação para se a tela '
                'apagar ou se você trocar de app. A tela fica acesa sozinha '
                'enquanto grava.',
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 4),
        Row(
          children: [
            Icon(Icons.lock_outline_rounded, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Sua localização só é usada enquanto a gravação está ativa.',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _mapView() {
    final scheme = Theme.of(context).colorScheme;
    final lineColor = _phase == _Phase.review
        ? scheme.primary
        : scheme.primaryContainer;
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: _points.isEmpty
            ? LocationService.fallbackCenter
            : _points.last,
        initialZoom: 18,
      ),
      children: [
        osmTiles(),
        PolylineLayer(
          polylines: [
            Polyline(points: _points, color: scheme.surface, strokeWidth: 11),
            Polyline(points: _points, color: lineColor, strokeWidth: 7),
          ],
        ),
        MarkerLayer(
          markers: [
            if (_points.isNotEmpty)
              Marker(
                point: _points.first,
                width: 30,
                height: 30,
                child: Semantics(
                  label: 'Início do trecho',
                  child: Icon(
                    Icons.trip_origin_rounded,
                    size: 30,
                    color: scheme.primary,
                  ),
                ),
              ),
            if (_points.length > 1)
              Marker(
                point: _points.last,
                width: 26,
                height: 26,
                child: _phase == _Phase.review
                    ? Semantics(
                        label: 'Fim do trecho',
                        child: Icon(
                          Icons.flag_circle_rounded,
                          size: 26,
                          color: scheme.primary,
                        ),
                      )
                    : const UserLocationMarker(),
              ),
          ],
        ),
      ],
    );
  }

  Widget _controls(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const big = Size.fromHeight(64);
    final bigText = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w800,
    );

    final status = switch (_phase) {
      _Phase.idle => null,
      _Phase.recording => _StatusLine(
        icon: Icons.fiber_manual_record_rounded,
        iconColor: scheme.error,
        pulse: true,
        text:
            'Gravando • ${Geo.formatDistance(_length)} • $_elapsed • '
            '${_points.length} pontos',
      ),
      _Phase.paused => _StatusLine(
        icon: Icons.pause_circle_filled_rounded,
        iconColor: scheme.primary,
        text: 'Pausado • ${Geo.formatDistance(_length)} • $_elapsed',
      ),
      _Phase.review => _StatusLine(
        icon: Icons.check_circle_rounded,
        iconColor: scheme.primary,
        text: 'Trecho gravado: ${Geo.formatDistance(_length)} em $_elapsed',
      ),
    };

    final buttons = switch (_phase) {
      _Phase.idle => [
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: big, textStyle: bigText),
          onPressed: _starting ? null : _start,
          icon: _starting
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                )
              : const Icon(Icons.fiber_manual_record_rounded, size: 28),
          label: Text(_starting ? 'Obtendo sua posição...' : 'Gravar trecho'),
        ),
      ],
      _Phase.recording => [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: big,
                  textStyle: bigText,
                ),
                onPressed: _pause,
                icon: const Icon(Icons.pause_rounded, size: 28),
                label: const Text('Pausar'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: big,
                  textStyle: bigText,
                ),
                onPressed: _finish,
                icon: const Icon(Icons.stop_rounded, size: 28),
                label: const Text('Finalizar'),
              ),
            ),
          ],
        ),
      ],
      _Phase.paused => [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: big,
                  textStyle: bigText,
                ),
                onPressed: _resume,
                icon: const Icon(Icons.play_arrow_rounded, size: 28),
                label: const Text('Retomar'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: big,
                  textStyle: bigText,
                ),
                onPressed: _finish,
                icon: const Icon(Icons.stop_rounded, size: 28),
                label: const Text('Finalizar'),
              ),
            ),
          ],
        ),
      ],
      _Phase.review => [
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: big, textStyle: bigText),
          onPressed: _details,
          icon: const Icon(Icons.edit_note_rounded, size: 28),
          label: const Text('Continuar para os detalhes'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(kTouchTarget),
                ),
                onPressed: _resume,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Gravar mais'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(kTouchTarget),
                ),
                onPressed: () async {
                  await _cancel();
                  if (mounted && _phase == _Phase.idle) await _start();
                },
                icon: const Icon(Icons.replay_rounded),
                label: const Text('Refazer'),
              ),
            ),
          ],
        ),
      ],
    };

    return Material(
      elevation: 8,
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (status != null) ...[status, const SizedBox(height: 12)],
            ...buttons,
            if (_phase == _Phase.recording || _phase == _Phase.paused)
              TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(kTouchTarget),
                ),
                onPressed: _cancel,
                icon: const Icon(Icons.close_rounded),
                label: const Text('Cancelar e descartar'),
              ),
            if (_voiceAvailable) ...[
              const SizedBox(height: 4),
              _VoiceBar(
                listening: _listening,
                heard: _heard,
                handsFree: _handsFree,
                onListen: _listenCommand,
                onHandsFree: _toggleHandsFree,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.icon,
    required this.iconColor,
    required this.text,
    this.pulse = false,
  });

  final IconData icon;
  final Color iconColor;
  final String text;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    Widget dot = Icon(icon, color: iconColor, size: 28);
    if (pulse && !still) dot = _Pulse(child: dot);
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          dot,
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pulsação suave do indicador "gravando" (desligada com animações
/// reduzidas).
class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});

  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: .35, end: 1.0).animate(_controller),
      child: widget.child,
    );
  }
}

class _VoiceBar extends StatelessWidget {
  const _VoiceBar({
    required this.listening,
    required this.heard,
    required this.handsFree,
    required this.onListen,
    required this.onHandsFree,
  });

  final bool listening;
  final String heard;
  final bool handsFree;
  final VoidCallback onListen;
  final ValueChanged<bool> onHandsFree;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(kTouchTarget),
            backgroundColor: listening ? scheme.secondaryContainer : null,
          ),
          onPressed: listening ? null : onListen,
          icon: Icon(listening ? Icons.hearing_rounded : Icons.mic_rounded),
          label: Text(
            listening
                ? (heard.isEmpty ? 'Ouvindo...' : 'Ouvindo: "$heard"')
                : 'Falar um comando',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        MergeSemantics(
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: handsFree,
            onChanged: onHandsFree,
            title: const Text('Ouvir comandos sem tocar na tela'),
          ),
        ),
      ],
    );
  }
}
