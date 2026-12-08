import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Mostra a animação de abertura e depois o app. Toque para pular.
class OpeningGate extends StatefulWidget {
  const OpeningGate({super.key, required this.child});

  final Widget child;

  @override
  State<OpeningGate> createState() => _OpeningGateState();
}

class _OpeningGateState extends State<OpeningGate> {
  var _done = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      child: _done
          ? KeyedSubtree(key: const ValueKey('app'), child: widget.child)
          : OpeningScreen(
              key: const ValueKey('opening'),
              onDone: () => setState(() => _done = true),
            ),
    );
  }
}

/// Tela de abertura: um caminho se abre em trechos, os trechos recebem
/// sinais de acessibilidade e um ponto guia percorre o trajeto.
class OpeningScreen extends StatefulWidget {
  const OpeningScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  /// Duração da animação completa.
  static const duration = Duration(milliseconds: 3200);

  /// Com "reduzir movimento" ligado: só o quadro final, por pouco tempo.
  static const reducedDuration = Duration(milliseconds: 900);

  @override
  State<OpeningScreen> createState() => _OpeningScreenState();
}

class _OpeningScreenState extends State<OpeningScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);
  var _reduced = false;
  var _started = false;
  var _finished = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _reduced = MediaQuery.of(context).disableAnimations;
    _c.duration = _reduced
        ? OpeningScreen.reducedDuration
        : OpeningScreen.duration;
    _c.forward().whenComplete(_finish);
  }

  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: Semantics(
        label: 'Via Livre. Abrindo o aplicativo. Toque para pular.',
        button: true,
        onTap: _finish,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _finish,
          child: ExcludeSemantics(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final t = _reduced ? 1.0 : _c.value;
                final title = _span(t, 0.70, 0.92, Curves.easeOutCubic);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(painter: _OpeningPainter(t)),
                    Align(
                      alignment: const Alignment(0, -0.66),
                      child: Opacity(
                        opacity: title,
                        child: Transform.translate(
                          offset: Offset(0, 18 * (1 - title)),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Via Livre',
                                style: textTheme.displaySmall?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.5,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'GPS assistivo e colaborativo',
                                style: textTheme.titleMedium?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Trecho [a, b] de [t] levado a 0..1 com a curva [curve].
double _span(double t, double a, double b, [Curve curve = Curves.linear]) =>
    curve.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

/// Cores inspiradas no ícone: roxo em cima, azul embaixo.
const _top = Color(0xFF7C3AED);
const _bottom = Color(0xFF1E3FBF);
const _ok = Color(0xFF16A34A);
const _warn = Color(0xFFF59E0B);
const _info = Color(0xFF2563EB);
const _tactile = Color(0xFFFACC15);

class _Sign {
  const _Sign(this.at, this.side, this.icon, this.color, this.start);

  /// Posição ao longo do caminho (0..1).
  final double at;

  /// -1 à esquerda, 1 à direita.
  final double side;
  final IconData icon;
  final Color color;

  /// Momento em que a placa aparece (0..1 da animação).
  final double start;
}

const _signs = [
  _Sign(0.18, 1, Icons.check_rounded, _ok, 0.34),
  _Sign(0.42, -1, Icons.priority_high_rounded, _warn, 0.42),
  _Sign(0.66, 1, Icons.accessible_forward_rounded, _info, 0.50),
];

/// Trechos com piso tátil de alerta (início e fim, 0..1 do caminho).
const _tactileStretches = [(0.30, 0.36), (0.58, 0.63)];

class _OpeningPainter extends CustomPainter {
  _OpeningPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;

    // Fundo em degradê, com um brilho suave onde o caminho termina.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h), [
          _top,
          _bottom,
        ]),
    );
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.36),
      w * 0.9,
      Paint()
        ..shader = ui.Gradient.radial(Offset(w * 0.5, h * 0.36), w * 0.9, [
          Colors.white.withValues(alpha: 0.16 * _span(t, 0.1, 0.6)),
          Colors.transparent,
        ]),
    );

    // O traçado do caminho: sai de baixo e sobe em curva até o horizonte.
    final path = Path()
      ..moveTo(w * 0.5, h * 1.02)
      ..cubicTo(w * 0.12, h * 0.84, w * 0.86, h * 0.64, w * 0.5, h * 0.44);
    final metric = path.computeMetrics().first;
    final len = metric.length;
    // Largura com perspectiva: larga perto, estreita ao longe.
    double widthAt(double p) => ui.lerpDouble(w * 0.5, w * 0.05, p)!;
    ui.Tangent at(double p) => metric.getTangentForOffset(len * p.clamp(0, 1))!;
    Offset normal(ui.Tangent tg) => Offset(-tg.vector.dy, tg.vector.dx);

    // Faixa do caminho entre [from] e [to], com [scale] da largura.
    Path ribbon(double from, double to, double scale) {
      final left = <Offset>[], right = <Offset>[];
      const steps = 56;
      for (var i = 0; i <= steps; i++) {
        final p = from + (to - from) * i / steps;
        final tg = at(p);
        final half = widthAt(p) * scale / 2;
        left.add(tg.position + normal(tg) * half);
        right.add(tg.position - normal(tg) * half);
      }
      return Path()..addPolygon([...left, ...right.reversed], true);
    }

    // O caminho se abre de perto para longe.
    final open = _span(t, 0.0, 0.46, Curves.easeOutCubic);
    final guideAt = _span(t, 0.46, 0.86, Curves.easeInOutCubic) * 0.96;
    if (open > 0) {
      canvas.drawPath(
        ribbon(0, open, 1.35),
        Paint()..color = Colors.white.withValues(alpha: 0.14),
      );
      canvas.drawPath(ribbon(0, open, 1), Paint()..color = Colors.white);
      // Trecho já percorrido pelo ponto guia fica verde-claro.
      if (guideAt > 0) {
        canvas.drawPath(
          ribbon(0, math.min(guideAt, open), 1),
          Paint()..color = const Color(0xFFDCFCE7),
        );
      }

      // Linha guia no centro, tracejada como o piso tátil direcional.
      const dashes = 22;
      for (var i = 0; i < dashes; i++) {
        final p0 = (i + 0.2) / dashes, p1 = (i + 0.7) / dashes;
        if (p0 > open) break;
        final a = at(p0).position, b = at(math.min(p1, open)).position;
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = _top.withValues(alpha: 0.55)
            ..strokeWidth = math.max(1.5, widthAt(p0) * 0.05)
            ..strokeCap = StrokeCap.round,
        );
      }

      // Trechos sinalizados com piso tátil de alerta (pontos amarelos).
      for (final (from, to) in _tactileStretches) {
        final appear = ((open - from) / (to - from)).clamp(0.0, 1.0);
        if (appear <= 0) continue;
        final dot = Paint()..color = _tactile.withValues(alpha: appear);
        const rows = 3, cols = 7;
        for (var r = 0; r < rows; r++) {
          final p = from + (to - from) * (r + 0.5) / rows;
          final tg = at(p);
          final width = widthAt(p);
          final radius = math.max(1.2, width * 0.035);
          for (var c = 0; c < cols; c++) {
            final x = (c - (cols - 1) / 2) / cols * width * 0.82;
            canvas.drawCircle(tg.position + normal(tg) * x, radius, dot);
          }
        }
      }
    }

    // Sinais ao lado dos trechos.
    for (final s in _signs) {
      final k = _span(t, s.start, s.start + 0.16, Curves.elasticOut);
      if (k <= 0) continue;
      final tg = at(s.at);
      final n = Offset(-tg.vector.dy, tg.vector.dx) * s.side;
      final base = tg.position + n * (widthAt(s.at) * 0.55);
      final r = ui.lerpDouble(w * 0.07, w * 0.045, s.at)!;
      final c = base + n * (r * 1.7) + Offset(0, -r * 0.8);
      final fade = k.clamp(0.0, 1.0);
      canvas.drawLine(
        base,
        c,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.7 * fade)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(
        c,
        r * k,
        Paint()..color = Colors.white.withValues(alpha: fade),
      );
      _icon(canvas, s.icon, c, r * 1.3 * k, s.color.withValues(alpha: fade));
    }

    // Destino no fim do caminho.
    final pin = _span(t, 0.62, 0.80, Curves.easeOutBack);
    if (pin > 0) {
      final end = at(1).position;
      _icon(
        canvas,
        Icons.location_on_rounded,
        end - Offset(0, w * 0.05 * pin),
        w * 0.12 * pin,
        Colors.white.withValues(alpha: pin.clamp(0, 1)),
      );
    }

    // Ponto guia: percorre o caminho e indica a direção.
    final g = _span(t, 0.44, 0.52);
    if (g > 0) {
      final tg = at(guideAt);
      final r = ui.lerpDouble(w * 0.055, w * 0.03, guideAt)!;
      final pulse = (t * 3.2) % 1;
      canvas.drawCircle(
        tg.position,
        r * (1.2 + pulse * 1.4),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.35 * (1 - pulse) * g)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      canvas.drawCircle(tg.position, r * g, Paint()..color = Colors.white);
      canvas.save();
      canvas.translate(tg.position.dx, tg.position.dy);
      // A seta aponta no sentido da caminhada (o caminho sobe).
      canvas.rotate(math.atan2(tg.vector.dy, tg.vector.dx) + math.pi / 2);
      _icon(canvas, Icons.navigation_rounded, Offset.zero, r * 1.25 * g, _top);
      canvas.restore();
    }
  }

  void _icon(
    Canvas canvas,
    IconData icon,
    Offset center,
    double size,
    Color color,
  ) {
    if (size <= 0.5) return;
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: size,
          color: color,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_OpeningPainter old) => old.t != t;
}
