import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/emergency_contacts_screen.dart';
import '../services/location_service.dart';
import '../services/location_share.dart';
import '../services/meeting_service.dart';
import '../state/app_state.dart';

/// Endereço de SMS para vários números com o texto pronto. O iOS usa `&`
/// antes do corpo; o Android, `?`.
Uri smsUri(List<String> numbers, String body) {
  final sep = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
      ? '&'
      : '?';
  return Uri.parse(
    'sms:${numbers.join(',')}${sep}body=${Uri.encodeComponent(body)}',
  );
}

/// WhatsApp com o texto pronto; a pessoa escolhe para quem enviar.
Uri whatsappUri(String body) =>
    Uri.parse('https://wa.me/?text=${Uri.encodeComponent(body)}');

/// WhatsApp direto para um número. Números brasileiros sem o código do
/// país ganham o 55.
Uri whatsappToUri(String dialNumber, String body) {
  var digits = dialNumber.replaceAll(RegExp(r'\D'), '');
  if (!dialNumber.startsWith('+') &&
      digits.length >= 10 &&
      digits.length <= 11) {
    digits = '55$digits';
  }
  return Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(body)}');
}

/// Mensagem de teste para um contato de emergência.
String contactTestMessage(String userName) =>
    'Teste do Via Livre: $userName cadastrou você como contato de emergência. '
    'Em um pedido de socorro de verdade, você recebe uma mensagem com a '
    'localização. Não precisa fazer nada agora.';

/// Mensagem de socorro com a posição atual (e o link do trajeto, se houver).
Future<String> sosMessage() async {
  final state = AppState.instance;
  final here = await LocationService.current();
  final token = LocationShare.instance.liveToken;
  return [
    '${state.displayName} pediu ajuda pelo Via Livre.',
    if (here.latLng != null) 'Localização: ${mapsLink(here.latLng!)}',
    if (token != null) 'Trajeto em tempo real: ${LiveShare.linkFor(token)}',
  ].join(' ');
}

/// Abre o SMS (ou o WhatsApp) para os contatos de emergência com a
/// localização. Se há um link do trajeto ativo, ele também fica em alerta.
Future<void> alertContacts({bool whatsapp = false}) async {
  final state = AppState.instance;
  final token = LocationShare.instance.liveToken;
  if (token != null) {
    unawaited(LiveShare.setAlert(token, true).catchError((_) {}));
  }
  final body = await sosMessage();
  final numbers = state.contacts
      .map((c) => c.dialNumber)
      .where((n) => n.isNotEmpty)
      .toList();
  final uri = whatsapp ? whatsappUri(body) : smsUri(numbers, body);
  final ok = await launchUrl(
    uri,
    mode: LaunchMode.externalApplication,
  ).catchError((_) => false);
  if (!ok) {
    state.announce(
      whatsapp
          ? 'Não foi possível abrir o WhatsApp.'
          : 'Não foi possível abrir as mensagens.',
    );
  }
}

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
    return SingleChildScrollView(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Pedir socorro',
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
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.errorContainer,
                  foregroundColor: scheme.onErrorContainer,
                  minimumSize: const Size.fromHeight(60),
                ),
                onPressed: () => _call(context, 'a Polícia', '190'),
                icon: const Icon(Icons.local_police_rounded),
                label: const Text('Polícia • 190'),
              ),
              const SizedBox(height: 10),
              if (contacts.isNotEmpty) ...[
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: () => alertContacts(),
                  icon: const Icon(Icons.sms_rounded),
                  label: const Text('Avisar contatos com minha localização'),
                ),
                const SizedBox(height: 10),
              ],
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
                onPressed: () => alertContacts(whatsapp: true),
                icon: const Icon(Icons.chat_rounded),
                label: const Text('Enviar localização pelo WhatsApp'),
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

  /// Tamanho medido depois do último desenho. Ler o tamanho durante o build
  /// falha quando o app avisa algo no mesmo quadro em que o botão é refeito.
  Size? _measured;

  Size get _size => _measured ?? _minSize;

  void _measure() {
    if (!mounted) return;
    final box = _buttonKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize && box.size != _measured) {
      setState(() => _measured = box.size);
    }
  }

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
            WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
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
