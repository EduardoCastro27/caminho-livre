import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/feedback_service.dart';
import '../services/guide_service.dart';
import '../services/location_share.dart';
import '../services/meeting_service.dart';
import '../services/safety.dart';
import '../state/app_state.dart';
import 'sos.dart';

/// Orientações de segurança, recolhidas por padrão.
class SafetyTipsCard extends StatelessWidget {
  const SafetyTipsCard({
    super.key,
    this.forGuide = false,
    this.expanded = false,
  });

  final bool forGuide;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final tips = [
      ...SafetyTips.forEveryone,
      ...forGuide ? SafetyTips.forGuide : SafetyTips.forPerson,
    ];
    return Card(
      child: ExpansionTile(
        initiallyExpanded: expanded,
        leading: const Icon(Icons.shield_rounded),
        title: const Text(
          'Dicas de segurança',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: const Text('Nunca envie dinheiro, Pix ou senhas.'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final t in tips)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(Icons.check_circle_outline_rounded, size: 18),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(t)),
                ],
              ),
            ),
          Text(
            SafetyTips.disclaimer,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Código do encontro, no aparelho de quem pediu. O guia precisa dele para
/// iniciar o acompanhamento.
class MeetingCodeCard extends StatefulWidget {
  const MeetingCodeCard({super.key, required this.request, this.onCode});

  final GuideRequest request;

  /// Avisa o código carregado (o chat usa para não deixar enviá-lo).
  final ValueChanged<String>? onCode;

  @override
  State<MeetingCodeCard> createState() => _MeetingCodeCardState();
}

class _MeetingCodeCardState extends State<MeetingCodeCard> {
  String? _code;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final code = await MeetingService.codeFor(widget.request);
      if (!mounted) return;
      setState(() => _code = code);
      widget.onCode?.call(code);
    } catch (_) {
      if (mounted) setState(() => _error = 'Não foi possível gerar o código.');
    }
  }

  Future<void> _renew() async {
    try {
      final code = await MeetingService.renewCode(widget.request);
      if (!mounted) return;
      setState(() => _code = code);
      widget.onCode?.call(code);
      AppState.instance.announce('Novo código do encontro: ${_spell(code)}.');
    } catch (_) {
      AppState.instance.announce('Não foi possível gerar outro código.');
    }
  }

  static String _spell(String code) => code.split('').join(' ');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = widget.request;
    final code = _code;
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Código do encontro',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 6),
            if (_error != null)
              Text(_error!)
            else if (code == null)
              const LinearProgressIndicator()
            else
              Semantics(
                label: 'Código do encontro: ${_spell(code)}',
                excludeSemantics: true,
                child: Text(
                  code,
                  style: TextStyle(
                    fontSize: 40,
                    letterSpacing: 12,
                    fontWeight: FontWeight.w900,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Text(
              'Diga este código só quando ${r.guideName} estiver com você. '
              'Não envie pelo chat nem por mensagem.',
              style: TextStyle(color: scheme.onPrimaryContainer),
            ),
            if (r.codeTries > 0) ...[
              const SizedBox(height: 8),
              Text(
                r.codeTriesLeft == 0
                    ? 'O guia errou o código ${r.codeTries} vezes. Se ele '
                          'está com você, gere outro código.'
                    : 'O guia já tentou ${r.codeTries} '
                          '${r.codeTries == 1 ? 'vez' : 'vezes'}.',
                style: TextStyle(
                  color: scheme.onPrimaryContainer,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _renew,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Gerar outro código'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// O guia digita o código que a pessoa disse. Devolve o código ou nulo.
Future<String?> askMeetingCode(BuildContext context, GuideRequest r) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Iniciar acompanhamento'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Peça a ${r.requesterName} o código de 4 números que aparece no '
            'aparelho de quem pediu. Isso confirma que vocês se encontraram. '
            '${r.codeTriesLeft} '
            '${r.codeTriesLeft == 1 ? 'tentativa restante' : 'tentativas restantes'}.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 28, letterSpacing: 10),
            decoration: const InputDecoration(labelText: 'Código'),
            onSubmitted: (v) {
              if (v.length == 4) Navigator.pop(context, v);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            if (controller.text.length == 4) {
              Navigator.pop(context, controller.text);
            }
          },
          child: const Text('Confirmar'),
        ),
      ],
    ),
  );
}

/// Motivos para encerrar por segurança.
const endReasons = [
  'Me senti inseguro(a)',
  'A pessoa não apareceu',
  'Pediu dinheiro ou algo em troca',
  'Comportamento inadequado',
  'Outro motivo',
];

/// Confirma o encerramento por segurança. Devolve o motivo ou nulo.
Future<String?> askEndForSafety(BuildContext context, {required bool byGuide}) {
  return showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Encerrar por segurança'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Text(
            byGuide
                ? 'O acompanhamento termina agora, sem penalidade para você. '
                      'Afaste-se e, se precisar, use o SOS.'
                : 'O acompanhamento termina agora e a sua localização deixa de '
                      'ser compartilhada. Se precisar, use o SOS.',
          ),
        ),
        for (final reason in endReasons)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, reason),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(reason, style: const TextStyle(fontSize: 16)),
            ),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context),
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Voltar',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Durante o acompanhamento, quem pediu manda aos contatos o link do
/// trajeto em tempo real.
class LiveShareCard extends StatelessWidget {
  const LiveShareCard({super.key, required this.request});

  final GuideRequest request;

  Future<void> _start(BuildContext context) async {
    final state = AppState.instance;
    final share = LocationShare.instance;
    try {
      if (!share.isSharing(request.id)) {
        await share.start(request.reference!);
        if (!share.isSharing(request.id)) {
          state.announce(share.error ?? 'Não foi possível usar a localização.');
          return;
        }
      }
      final token =
          share.liveToken ??
          await LiveShare.create(
            ownerId: state.user!.uid,
            ownerName: state.displayName,
            request: request,
          );
      await share.attachLive(token);
      if (context.mounted) await shareLiveLink(context, token, request);
    } catch (_) {
      state.announce('Não foi possível criar o link do trajeto.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final share = LocationShare.instance;
    return ListenableBuilder(
      listenable: share,
      builder: (context, _) {
        final token = share.isSharing(request.id) ? share.liveToken : null;
        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Avise seus contatos de confiança',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  token == null
                      ? 'Eles recebem um link para ver o trajeto em tempo real '
                            'até o fim do acompanhamento.'
                      : 'Link ativo: seus contatos veem onde você está até o '
                            'fim do acompanhamento.',
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: token == null
                      ? FilledButton.icon(
                          onPressed: () => _start(context),
                          icon: const Icon(Icons.share_rounded),
                          label: const Text('Enviar link do trajeto'),
                        )
                      : OutlinedButton.icon(
                          onPressed: () =>
                              shareLiveLink(context, token, request),
                          icon: const Icon(Icons.share_rounded),
                          label: const Text('Enviar o link de novo'),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Opções para mandar o link: SMS para os contatos, WhatsApp ou copiar.
Future<void> shareLiveLink(
  BuildContext context,
  String token,
  GuideRequest request,
) {
  final state = AppState.instance;
  final text = trustedContactsMessage(
    personName: state.displayName,
    guideName: request.guideName,
    link: LiveShare.linkFor(token),
  );
  final numbers = state.contacts
      .map((c) => c.dialNumber)
      .where((n) => n.isNotEmpty)
      .toList();
  Future<void> open(Uri uri) async {
    final ok = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    if (!ok) state.announce('Não foi possível abrir o aplicativo.');
  }

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Enviar link do trajeto',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            if (numbers.isNotEmpty) ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
                onPressed: () {
                  Navigator.pop(context);
                  open(smsUri(numbers, text));
                },
                icon: const Icon(Icons.sms_rounded),
                label: Text(
                  'SMS para ${numbers.length} '
                  '${numbers.length == 1 ? 'contato' : 'contatos'} de emergência',
                ),
              ),
              const SizedBox(height: 10),
            ],
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: () {
                Navigator.pop(context);
                open(whatsappUri(text));
              },
              icon: const Icon(Icons.chat_rounded),
              label: const Text('WhatsApp'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: () {
                Navigator.pop(context);
                Clipboard.setData(ClipboardData(text: text));
                state.announce('Link copiado.', speakIt: false);
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copiar link'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Pergunta "Está tudo bem?" quando a pessoa fica parada muito tempo durante
/// o acompanhamento. Sem resposta em [answerTime], abre o SOS e põe o link do
/// trajeto em alerta para os contatos.
class StillnessGuard extends StatefulWidget {
  const StillnessGuard({super.key, required this.child});

  final Widget child;

  static const answerTime = Duration(seconds: 60);

  @override
  State<StillnessGuard> createState() => _StillnessGuardState();
}

class _StillnessGuardState extends State<StillnessGuard> {
  final _alert = LocationShare.instance.stillAlert;
  var _open = false;

  @override
  void initState() {
    super.initState();
    _alert.addListener(_onAlert);
  }

  @override
  void dispose() {
    _alert.removeListener(_onAlert);
    super.dispose();
  }

  Future<void> _onAlert() async {
    if (!_alert.value || _open || !mounted) return;
    _open = true;
    AppState.instance.announce(
      'Você está parado há algum tempo. Está tudo bem?',
      tone: AlertTone.warning,
    );
    final timer = Timer(StillnessGuard.answerTime, () {
      if (mounted) Navigator.of(context, rootNavigator: true).pop(false);
    });
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.help_rounded, size: 36),
        title: const Text('Está tudo bem?'),
        content: const Text(
          'Você está parado há mais de 10 minutos durante o acompanhamento. '
          'Se não responder em 1 minuto, o app abre o socorro e avisa quem '
          'tem o link do trajeto.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Preciso de ajuda'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(140, 56)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Estou bem'),
          ),
        ],
      ),
    );
    timer.cancel();
    _open = false;
    final share = LocationShare.instance;
    if (ok == true) {
      share.confirmOk();
      return;
    }
    final token = share.liveToken;
    if (token != null) {
      unawaited(LiveShare.setAlert(token, true).catchError((_) {}));
    }
    share.confirmOk();
    if (mounted) await showSosSheet(context);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
