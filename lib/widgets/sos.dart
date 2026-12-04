import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/emergency_contacts_screen.dart';
import '../state/app_state.dart';

/// Abre a janela de emergência com ligação rápida para os contatos.
Future<void> showSosSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => const _SosSheet(),
  );
}

class _SosSheet extends StatelessWidget {
  const _SosSheet();

  Future<void> _call(BuildContext context, String name, String number) async {
    AppState.instance.announce('Ligando para $name.');
    final ok = await launchUrl(Uri(scheme: 'tel', path: number))
        .catchError((_) => false);
    if (!ok && context.mounted) {
      AppState.instance.announce(
        'Não foi possível abrir o discador. Número: $number',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final contacts = AppState.instance.contacts;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Ligar para emergência',
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 16),
            if (contacts.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Nenhum contato de emergência cadastrado.'),
              ),
            for (final (index, contact) in contacts.indexed) ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: index == 0
                      ? scheme.error
                      : scheme.secondaryContainer,
                  foregroundColor: index == 0
                      ? scheme.onError
                      : scheme.onSecondaryContainer,
                  minimumSize: const Size.fromHeight(60),
                ),
                onPressed: () =>
                    _call(context, contact.name, contact.dialNumber),
                icon: const Icon(Icons.call_rounded),
                label: Text(
                  '${contact.name} (${contact.relation.split('•').first.trim()})',
                ),
              ),
              const SizedBox(height: 10),
            ],
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.errorContainer,
                foregroundColor: scheme.onErrorContainer,
                minimumSize: const Size.fromHeight(60),
              ),
              onPressed: () => _call(context, 'SAMU', '192'),
              icon: const Icon(Icons.local_hospital_rounded),
              label: const Text('SAMU • 192'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const EmergencyContactsScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.settings_phone_rounded),
              label: const Text('Gerenciar contatos de emergência'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Botão flutuante de SOS. Pode ser arrastado, mas ao soltar se prende à
/// lateral (esquerda ou direita) mais próxima, para não cobrir o conteúdo.
class SosBubble extends StatefulWidget {
  const SosBubble({
    super.key,
    this.verticalFraction = .5,
    this.startOnRight = true,
  });

  /// Lateral inicial, antes de a pessoa arrastar o botão.
  final bool startOnRight;

  /// Altura inicial do botão, como fração da tela.
  final double verticalFraction;

  @override
  State<SosBubble> createState() => _SosBubbleState();
}

class _SosBubbleState extends State<SosBubble> {
  static const _margin = 12.0;
  static const _minSize = Size(112, 56);

  final _buttonKey = GlobalKey();

  /// Lateral em que o botão está preso.
  late bool _onRight = widget.startOnRight;

  /// Distância do topo, definida pelo usuário ao arrastar.
  double? _top;

  /// Posição livre enquanto o dedo arrasta; nula quando o botão está preso.
  Offset? _dragging;

  Size get _size => _buttonKey.currentContext?.size ?? _minSize;

  void _snap(BoxConstraints constraints) {
    final drag = _dragging;
    if (drag == null) return;
    final center = drag.dx + _size.width / 2;
    final onRight = center >= constraints.maxWidth / 2;
    setState(() {
      _onRight = onRight;
      _top = drag.dy;
      _dragging = null;
    });
    AppState.instance.announce(
      'Botão SOS fixado na lateral ${onRight ? 'direita' : 'esquerda'}.',
      speakIt: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        if (!AppState.instance.sosBubbleEnabled) {
          return const SizedBox.shrink();
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final size = _size;
            final maxLeft = math.max(
              _margin,
              constraints.maxWidth - size.width - _margin,
            );
            final maxTop = math.max(
              _margin,
              constraints.maxHeight - size.height - _margin,
            );
            final docked = Offset(
              _onRight ? maxLeft : _margin,
              (_top ?? constraints.maxHeight * widget.verticalFraction).clamp(
                _margin,
                maxTop,
              ),
            );
            final pos = _dragging == null
                ? docked
                : Offset(
                    _dragging!.dx.clamp(_margin, maxLeft),
                    _dragging!.dy.clamp(_margin, maxTop),
                  );
            final scheme = Theme.of(context).colorScheme;
            return Stack(
              children: [
                AnimatedPositioned(
                  // Sem animação durante o arraste; ao soltar, desliza até a
                  // lateral.
                  duration:
                      _dragging == null &&
                          !MediaQuery.disableAnimationsOf(context)
                      ? const Duration(milliseconds: 250)
                      : Duration.zero,
                  curve: Curves.easeOutCubic,
                  left: pos.dx,
                  top: pos.dy,
                  child: GestureDetector(
                    onPanStart: (_) => setState(() => _dragging = pos),
                    onPanUpdate: (d) => setState(
                      () => _dragging = (_dragging ?? pos) + d.delta,
                    ),
                    onPanEnd: (_) => _snap(constraints),
                    onPanCancel: () => _snap(constraints),
                    child: Semantics(
                      button: true,
                      label:
                          'SOS: ligar rápido para contato de emergência. '
                          'Arraste para mudar de lateral.',
                      excludeSemantics: true,
                      child: FilledButton.icon(
                        key: _buttonKey,
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.error,
                          foregroundColor: scheme.onError,
                          shape: const StadiumBorder(),
                          minimumSize: _minSize,
                          elevation: 6,
                        ),
                        onPressed: () => showSosSheet(context),
                        icon: const Icon(Icons.call_rounded),
                        label: const Text('SOS'),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
