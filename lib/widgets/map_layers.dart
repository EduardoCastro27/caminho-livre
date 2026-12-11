import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../config/services_config.dart';
import '../models/community.dart';
import '../models/indicator.dart';
import '../services/geo.dart';
import '../services/route_service.dart';
import '../services/street_data.dart';

const osmUserAgent = 'br.com.vialivre.app';

TileLayer osmTiles() => TileLayer(
  urlTemplate: ServicesConfig.tileUrl,
  userAgentPackageName: osmUserAgent,
);

/// Padrão de traço por nível, para que a diferença não dependa só da cor.
StrokePattern patternFor(IndicatorLevel level) => switch (level) {
  IndicatorLevel.safe => const StrokePattern.solid(),
  IndicatorLevel.caution => StrokePattern.dashed(segments: const [14, 8]),
  IndicatorLevel.blocked => StrokePattern.dotted(spacingFactor: 1.6),
};

/// Linhas dos trechos mapeados pela comunidade. Registros possivelmente
/// desatualizados aparecem mais claros. Com [onTap], tocar na linha abre o
/// detalhe do trecho.
class CommunitySegmentsLayer extends StatefulWidget {
  const CommunitySegmentsLayer({
    super.key,
    required this.segments,
    this.hideBlocked = false,
    this.onTap,
  });

  final List<CommunitySegment> segments;
  final bool hideBlocked;
  final ValueChanged<CommunitySegment>? onTap;

  @override
  State<CommunitySegmentsLayer> createState() => _CommunitySegmentsLayerState();
}

class _CommunitySegmentsLayerState extends State<CommunitySegmentsLayer> {
  final LayerHitNotifier<CommunitySegment> _hits = ValueNotifier(null);

  @override
  void dispose() {
    _hits.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    // De perto, o trecho vai para a calçada e ganha borda; de longe, fica
    // uma linha fina no traçado suavizado, para não poluir o mapa.
    final near = camera.zoom >= sidewalkZoom;
    final visible = [
      for (final s in widget.segments)
        if (s.level != null &&
            s.points.length > 1 &&
            !(widget.hideBlocked && s.level == IndicatorLevel.blocked))
          s,
    ];
    final data = StreetData.instance;
    if (near) {
      final bounds = camera.visibleBounds;
      data.ensure([
        for (final s in visible)
          for (final p in [s.points.first, s.points.last])
            if (bounds.contains(p)) p,
      ]);
    }
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) => _build(context, visible, near, data),
    );
  }

  Widget _build(
    BuildContext context,
    List<CommunitySegment> visible,
    bool near,
    StreetData data,
  ) {
    final layer = PolylineLayer<CommunitySegment>(
      hitNotifier: widget.onTap == null ? null : _hits,
      minimumHitbox: 16,
      polylines: [
        for (final s in visible)
          Polyline<CommunitySegment>(
            points: near
                ? data.placed(s.id, s.points)
                : data.smoothed(s.id, s.points),
            color: s.level!
                .color(context)
                .withValues(alpha: s.possiblyOutdated ? .5 : 1),
            strokeWidth: near ? 6 : 3.5,
            borderStrokeWidth: near ? 2 : 0,
            borderColor: Colors.white.withValues(alpha: .9),
            pattern: patternFor(s.level!),
            strokeCap: StrokeCap.round,
            strokeJoin: StrokeJoin.round,
            hitValue: s,
          ),
      ],
    );
    if (widget.onTap == null) return layer;
    return GestureDetector(
      onTap: () {
        final hit = _hits.value?.hitValues.firstOrNull;
        if (hit != null) widget.onTap!(hit);
      },
      child: layer,
    );
  }
}

/// Marcadores dos obstáculos registrados, com ícone do nível.
class CommunityReportsLayer extends StatelessWidget {
  const CommunityReportsLayer({
    super.key,
    required this.reports,
    this.onTap,
    this.hideBlocked = false,
  });

  final List<CommunityReport> reports;
  final ValueChanged<CommunityReport>? onTap;
  final bool hideBlocked;

  @override
  Widget build(BuildContext context) {
    return MarkerLayer(
      markers: [
        for (final r in reports)
          if (!(hideBlocked && r.effectiveLevel == IndicatorLevel.blocked))
            Marker(
              point: r.point,
              width: 48,
              height: 48,
              child: WarningPin(
                level: r.effectiveLevel,
                outdated: r.possiblyOutdated,
                label:
                    '${r.effectiveLevel.label}: ${r.reason}. ${r.address}'
                    '${r.possiblyOutdated ? ". Possivelmente desatualizado" : ""}',
                onTap: onTap == null ? null : () => onTap!(r),
              ),
            ),
      ],
    );
  }
}

/// Zoom a partir do qual os trechos aparecem na calçada.
const sidewalkZoom = 16.0;

/// Rota no estilo dos apps de navegação: linha grossa e contínua, com
/// contorno escuro, e no meio a faixa do nível de cada parte (contínua,
/// tracejada ou pontilhada, como na legenda). Com [progress], o que já foi
/// percorrido fica cinza.
class RouteLayer extends StatelessWidget {
  const RouteLayer({
    super.key,
    required this.route,
    this.faded = false,
    this.progress = 0,
  });

  final AccessibleRoute route;
  final bool faded;

  /// Metros já percorridos desde o início da rota.
  final double progress;

  /// Contorno da rota: escuro, contrasta com o mapa claro e com o miolo branco.
  static const casing = Color(0xFF1E1B4B);
  static const walked = Color(0xFFB4B4C0);
  static const walkedCasing = Color(0xFF6B6B7B);

  @override
  Widget build(BuildContext context) {
    if (faded) {
      return PolylineLayer(
        polylines: [
          Polyline(
            points: route.points,
            color: const Color(0xFFD4D4DC),
            strokeWidth: 7,
            borderStrokeWidth: 2,
            borderColor: walkedCasing,
            strokeCap: StrokeCap.round,
            strokeJoin: StrokeJoin.round,
          ),
        ],
      );
    }
    final cum = route.cumulative;
    final total = cum.isEmpty ? 0.0 : cum.last;
    final done = progress.clamp(0.0, total);
    final started = done > 1;
    return PolylineLayer(
      polylines: [
        if (started)
          Polyline(
            points: Geo.slice(route.points, cum, 0, done),
            color: walked,
            strokeWidth: 12,
            borderStrokeWidth: 2.5,
            borderColor: walkedCasing,
            strokeCap: StrokeCap.round,
            strokeJoin: StrokeJoin.round,
          ),
        if (done < total - 1)
          Polyline(
            points: started
                ? Geo.slice(route.points, cum, done, total)
                : route.points,
            color: Colors.white,
            strokeWidth: 16,
            borderStrokeWidth: 3.5,
            borderColor: casing,
            strokeCap: StrokeCap.round,
            strokeJoin: StrokeJoin.round,
          ),
        for (final piece in route.pieces)
          if (piece.end > done + 1)
            Polyline(
              points: piece.start >= done
                  ? piece.points
                  : Geo.slice(route.points, cum, done, piece.end),
              color: piece.level.color(context),
              strokeWidth: 7,
              pattern: patternFor(piece.level),
              strokeCap: piece.level == IndicatorLevel.safe
                  ? StrokeCap.round
                  : StrokeCap.butt,
            ),
      ],
    );
  }
}

/// Círculo suave com a precisão do GPS em volta da pessoa.
class AccuracyLayer extends StatelessWidget {
  const AccuracyLayer({super.key, required this.center, required this.meters});

  final LatLng center;
  final double meters;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return CircleLayer(
      circles: [
        CircleMarker(
          point: center,
          radius: meters.clamp(4, 80),
          useRadiusInMeter: true,
          color: color.withValues(alpha: .14),
          borderColor: color.withValues(alpha: .45),
          borderStrokeWidth: 1.5,
        ),
      ],
    );
  }
}

/// Faixas de pedestres do OpenStreetMap, com símbolo próprio. Com [along],
/// só as que ficam perto dessa linha (a rota); sem ela, as da área visível.
class CrossingsLayer extends StatelessWidget {
  const CrossingsLayer({super.key, this.along, this.minZoom = 17});

  final List<LatLng>? along;
  final double minZoom;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    if (camera.zoom < minZoom) return const SizedBox.shrink();
    final data = StreetData.instance;
    if (along == null) data.ensure([camera.center]);
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final b = camera.visibleBounds;
        final points = along != null
            ? data.crossingsAlong(along!)
            : data.crossingsIn(b.south, b.west, b.north, b.east);
        return MarkerLayer(
          rotate: true,
          markers: [
            for (final p in points)
              Marker(
                point: p,
                width: 24,
                height: 24,
                child: const CrossingIcon(),
              ),
          ],
        );
      },
    );
  }
}

/// Símbolo de faixa de pedestres: listras brancas e pretas.
class CrossingIcon extends StatelessWidget {
  const CrossingIcon({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Faixa de pedestres',
      excludeSemantics: true,
      child: const CustomPaint(painter: _ZebraPainter()),
    );
  }
}

class _ZebraPainter extends CustomPainter {
  const _ZebraPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.width * .22),
    );
    canvas
      ..drawShadow(Path()..addRRect(r), Colors.black, 2, false)
      ..drawRRect(r, Paint()..color = Colors.white)
      ..save()
      ..clipRRect(r);
    final stripe = Paint()..color = const Color(0xFF111827);
    final w = size.width / 7;
    for (var i = 1; i < 7; i += 2) {
      canvas.drawRect(
        Rect.fromLTWH(i * w, size.height * .18, w, size.height * .64),
        stripe,
      );
    }
    canvas
      ..restore()
      ..drawRRect(
        r,
        Paint()
          ..color = const Color(0xFF111827)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
  }

  @override
  bool shouldRepaint(_ZebraPainter old) => false;
}

class LevelPin extends StatelessWidget {
  const LevelPin({
    super.key,
    required this.level,
    this.label,
    this.onTap,
    this.outdated = false,
  });

  final IndicatorLevel level;
  final bool outdated;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: label ?? level.label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: outdated ? .55 : 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: level.color(context),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const [
                BoxShadow(color: Color(0x44000000), blurRadius: 8),
              ],
            ),
            child: Center(
              child: Icon(level.icon, color: level.onColor(context), size: 22),
            ),
          ),
        ),
      ),
    );
  }
}

class UserLocationMarker extends StatelessWidget {
  const UserLocationMarker({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Sua localização',
      child: Container(
        decoration: BoxDecoration(
          color: scheme.primary,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 4),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: .35),
              blurRadius: 0,
              spreadRadius: 8,
            ),
          ],
        ),
      ),
    );
  }
}

/// Legenda dos três níveis: ícone + cor + texto.
class LevelLegend extends StatelessWidget {
  const LevelLegend({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label:
          'Legenda: verde regular, laranja atenção, vermelho bloqueado. '
          'Os níveis também usam ícones e tipos de linha diferentes.',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest.withValues(alpha: .95),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final level in IndicatorLevel.values)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(level.icon, size: 18, color: level.color(context)),
                  const SizedBox(width: 4),
                  Text(
                    compact
                        ? level.label
                        : '${level.colorName} • ${level.label}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

LatLngBounds? boundsOf(List<LatLng> points) =>
    points.length < 2 ? null : LatLngBounds.fromPoints(points);

/// Placa de aviso triangular (como no desenho de referência): borda laranja
/// com "!" para atenção e borda vermelha com "✕" para inacessível.
class WarningPin extends StatelessWidget {
  const WarningPin({
    super.key,
    required this.level,
    this.label,
    this.onTap,
    this.outdated = false,
    this.size = 44,
  });

  final IndicatorLevel level;
  final String? label;
  final VoidCallback? onTap;
  final bool outdated;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (level == IndicatorLevel.safe) {
      return LevelPin(level: level, label: label, onTap: onTap);
    }
    final color = level.color(context);
    return Semantics(
      button: onTap != null,
      label: label ?? level.label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: outdated ? .55 : 1,
          child: CustomPaint(
            size: Size.square(size),
            painter: _TrianglePainter(border: color),
            child: SizedBox.square(
              dimension: size,
              child: Padding(
                padding: EdgeInsets.only(top: size * .28),
                child: Icon(
                  level == IndicatorLevel.blocked
                      ? Icons.close_rounded
                      : Icons.priority_high_rounded,
                  size: size * .42,
                  color: Colors.black,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TrianglePainter extends CustomPainter {
  const _TrianglePainter({required this.border});

  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(w / 2, h * .08)
      ..lineTo(w * .96, h * .9)
      ..lineTo(w * .04, h * .9)
      ..close();
    canvas
      ..drawShadow(path, Colors.black, 3, false)
      ..drawPath(path, Paint()..color = Colors.white)
      ..drawPath(
        path,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .09
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_TrianglePainter old) => old.border != border;
}

/// Seta da pessoa apontando para onde ela caminha. Sem direção conhecida,
/// mostra um ponto.
class UserHeadingMarker extends StatelessWidget {
  const UserHeadingMarker({super.key, this.heading});

  /// Graus a partir do norte. Num mapa girado, o marcador gira junto e a
  /// seta continua apontando para onde a pessoa vai.
  final double? heading;

  static const color = Color(0xFF16A34A);

  @override
  Widget build(BuildContext context) {
    final h = heading;
    if (h == null) return const UserLocationMarker();
    return Semantics(
      label: 'Sua localização, caminhando para ${_compass(h)}',
      child: Transform.rotate(
        angle: h * 3.141592653589793 / 180,
        child: const CustomPaint(painter: _ArrowPainter()),
      ),
    );
  }

  static String _compass(double h) {
    const names = [
      'o norte',
      'o nordeste',
      'o leste',
      'o sudeste',
      'o sul',
      'o sudoeste',
      'o oeste',
      'o noroeste',
    ];
    return names[((h + 22.5) % 360 ~/ 45)];
  }
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // Triângulo apontando para cima (norte); a rotação dá a direção.
    final path = Path()
      ..moveTo(w / 2, 0)
      ..lineTo(w, h)
      ..lineTo(w / 2, h * .78)
      ..lineTo(0, h)
      ..close();
    canvas
      ..drawShadow(path, Colors.black, 3, false)
      ..drawPath(
        path,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawPath(path, Paint()..color = UserHeadingMarker.color);
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => false;
}

/// Círculo discreto mostrando a área coberta pelo mapa e pelos alertas.
class CoverageCircleLayer extends StatelessWidget {
  const CoverageCircleLayer({
    super.key,
    required this.center,
    required this.radius,
  });

  final LatLng center;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CircleLayer(
      circles: [
        CircleMarker(
          point: center,
          radius: radius,
          useRadiusInMeter: true,
          color: UserHeadingMarker.color.withValues(alpha: .05),
          borderColor: UserHeadingMarker.color.withValues(alpha: .75),
          borderStrokeWidth: 2.5,
        ),
      ],
    );
  }
}
