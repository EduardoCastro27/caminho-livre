import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../config/services_config.dart';
import '../models/community.dart';
import '../models/indicator.dart';
import '../services/route_service.dart';

const osmUserAgent = 'br.com.caminholivre.app';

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
    final layer = PolylineLayer<CommunitySegment>(
      hitNotifier: widget.onTap == null ? null : _hits,
      minimumHitbox: 16,
      polylines: [
        for (final s in widget.segments)
          if (s.level != null &&
              !(widget.hideBlocked && s.level == IndicatorLevel.blocked))
            Polyline<CommunitySegment>(
              points: s.points,
              color: s.level!
                  .color(context)
                  .withValues(alpha: s.possiblyOutdated ? .45 : .85),
              strokeWidth: 6,
              pattern: patternFor(s.level!),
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

/// Rota desenhada por partes coloridas conforme o nível de cada trecho.
class RouteLayer extends StatelessWidget {
  const RouteLayer({super.key, required this.route, this.faded = false});

  final AccessibleRoute route;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.surface;
    return PolylineLayer(
      polylines: [
        Polyline(
          points: route.points,
          color: faded ? Colors.grey.withValues(alpha: .6) : outline,
          strokeWidth: faded ? 6 : 11,
        ),
        if (!faded)
          for (final piece in route.pieces)
            Polyline(
              points: piece.points,
              color: piece.level.color(context),
              strokeWidth: 7,
              pattern: patternFor(piece.level),
            ),
      ],
    );
  }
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

  /// Graus a partir do norte (o mapa fica sempre com o norte para cima).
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
