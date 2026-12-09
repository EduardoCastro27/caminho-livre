import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/moderation.dart';
import '../services/voice_input_service.dart';
import '../state/app_state.dart';

/// Abre a denúncia de uma pessoa. Pode bloquear junto.
Future<void> showReportSheet(
  BuildContext context, {
  required String targetId,
  required String targetName,
  required String where,
  String requestId = '',
  String? initialReason,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _ReportSheet(
    targetId: targetId,
    targetName: targetName,
    where: where,
    requestId: requestId,
    initialReason: initialReason,
  ),
);

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({
    required this.targetId,
    required this.targetName,
    required this.where,
    required this.requestId,
    this.initialReason,
  });

  final String targetId;
  final String targetName;
  final String where;
  final String requestId;
  final String? initialReason;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _details = TextEditingController();
  late String? _reason = widget.initialReason;
  var _block = true;
  var _sending = false;
  var _voice = false;
  var _dictating = false;

  @override
  void initState() {
    super.initState();
    VoiceInput.instance.init().then((ok) {
      if (mounted) setState(() => _voice = ok);
    });
  }

  @override
  void dispose() {
    VoiceInput.instance.stop();
    _details.dispose();
    super.dispose();
  }

  Future<void> _dictate() async {
    setState(() => _dictating = true);
    final before = _details.text.trim();
    final text = await VoiceInput.instance.listenOnce(
      listenFor: const Duration(seconds: 30),
      onPartial: (words) {
        if (mounted) {
          _details.text = [before, words].where((e) => e.isNotEmpty).join(' ');
        }
      },
    );
    if (!mounted) return;
    setState(() => _dictating = false);
    if (text != null) {
      _details.text = [before, text].where((e) => e.isNotEmpty).join(' ');
    }
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null) return;
    final state = AppState.instance;
    final uid = state.user!.uid;
    setState(() => _sending = true);
    try {
      await Moderation.report(
        reporterId: uid,
        targetId: widget.targetId,
        targetName: widget.targetName,
        reason: reason,
        details: _details.text,
        requestId: widget.requestId,
        where: widget.where,
      );
      if (_block) {
        await Moderation.block(
          blocker: uid,
          blocked: widget.targetId,
          blockedName: widget.targetName,
        );
      }
      state.announce(
        'Denúncia enviada. A equipe vai analisar'
        '${_block ? ' e ${widget.targetName} foi bloqueado(a)' : ''}. '
        'Obrigado por avisar.',
        assistive: !state.isGuideMode,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      state.announce(
        'Não foi possível enviar a denúncia agora.',
        assistive: !state.isGuideMode,
      );
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Denunciar ${widget.targetName}',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'A equipe analisa cada denúncia. A pessoa não fica sabendo quem '
              'denunciou. Em perigo, use o SOS.',
            ),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: _reason,
              onChanged: (v) => setState(() => _reason = v),
              child: Column(
                children: [
                  for (final r in reportReasons)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: r,
                      title: Text(r),
                    ),
                ],
              ),
            ),
            TextField(
              controller: _details,
              maxLines: 4,
              maxLength: 1000,
              decoration: InputDecoration(
                labelText: 'O que aconteceu? (opcional)',
                suffixIcon: _voice
                    ? IconButton(
                        tooltip: _dictating ? 'Parar de ditar' : 'Ditar',
                        onPressed: _dictating
                            ? VoiceInput.instance.stop
                            : _dictate,
                        icon: Icon(
                          _dictating ? Icons.stop_rounded : Icons.mic_rounded,
                        ),
                      )
                    : null,
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _block,
              onChanged: (v) => setState(() => _block = v ?? false),
              title: Text('Também bloquear ${widget.targetName}'),
              subtitle: const Text(
                'Vocês deixam de se ver nas listas e não chegam novos pedidos '
                'entre vocês.',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: _reason == null || _sending ? null : _send,
              icon: const Icon(Icons.flag_rounded),
              label: Text(_sending ? 'Enviando...' : 'Enviar denúncia'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Confirma e bloqueia uma pessoa.
Future<void> confirmBlock(
  BuildContext context, {
  required String targetId,
  required String targetName,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Bloquear $targetName?'),
      content: const Text(
        'Vocês deixam de se ver nas listas e não chegam novos pedidos entre '
        'vocês. Você pode desbloquear em Perfil > Pessoas bloqueadas.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Bloquear'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final state = AppState.instance;
  try {
    await Moderation.block(
      blocker: state.user!.uid,
      blocked: targetId,
      blockedName: targetName,
    );
    state.announce(
      '$targetName foi bloqueado(a).',
      speakIt: false,
      assistive: !state.isGuideMode,
    );
  } catch (_) {
    state.announce(
      'Não foi possível bloquear agora.',
      assistive: !state.isGuideMode,
    );
  }
}

/// Menu "Denunciar / Bloquear" para cartões de pedido e para o chat.
class SafetyMenuButton extends StatelessWidget {
  const SafetyMenuButton({
    super.key,
    required this.targetId,
    required this.targetName,
    required this.where,
    this.requestId = '',
  });

  final String targetId;
  final String targetName;
  final String where;
  final String requestId;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Denunciar ou bloquear $targetName',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (v) {
        if (v == 'report') {
          showReportSheet(
            context,
            targetId: targetId,
            targetName: targetName,
            where: where,
            requestId: requestId,
          );
        } else {
          confirmBlock(context, targetId: targetId, targetName: targetName);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: 'report',
          child: ListTile(
            leading: Icon(Icons.flag_rounded),
            title: Text('Denunciar'),
          ),
        ),
        PopupMenuItem(
          value: 'block',
          child: ListTile(
            leading: Icon(Icons.block_rounded),
            title: Text('Bloquear'),
          ),
        ),
      ],
    );
  }
}

/// Aviso de advertência, suspensão ou banimento da conta.
class ModerationBanner extends StatelessWidget {
  const ModerationBanner({super.key, required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<ModerationStatus>(
      stream: Moderation.statusOf(uid),
      builder: (context, snap) {
        final status = snap.data ?? ModerationStatus.none;
        final message = status.messageAt(DateTime.now());
        if (message.isEmpty) return const SizedBox.shrink();
        final serious = status.restrictedAt(DateTime.now());
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Semantics(
            liveRegion: true,
            child: Card(
              color: serious ? scheme.errorContainer : scheme.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      message,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: serious
                            ? scheme.onErrorContainer
                            : scheme.onTertiaryContainer,
                      ),
                    ),
                    if (status.reason.isNotEmpty)
                      Text(
                        'Motivo: ${status.reason}',
                        style: TextStyle(
                          color: serious
                              ? scheme.onErrorContainer
                              : scheme.onTertiaryContainer,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Pessoas que você bloqueou, com a opção de desbloquear.
class BlockedScreen extends StatelessWidget {
  const BlockedScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const BlockedScreen()));

  @override
  Widget build(BuildContext context) {
    final uid = AppState.instance.user?.uid;
    return Scaffold(
      appBar: AppBar(title: const Text('Pessoas bloqueadas')),
      body: uid == null
          ? const Center(child: Text('Entre na sua conta.'))
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: Moderation.myBlocks(uid),
              builder: (context, snap) {
                if (!snap.hasData && !snap.hasError) {
                  return const Center(child: CircularProgressIndicator());
                }
                final docs = snap.data?.docs ?? const [];
                if (docs.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Você não bloqueou ninguém.'),
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final d in docs)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.block_rounded),
                          title: Text(
                            d.data()['blockedName'] as String? ?? 'Pessoa',
                          ),
                          trailing: TextButton(
                            onPressed: () => Moderation.unblock(
                              uid,
                              d.data()['blocked'] as String? ?? '',
                            ),
                            child: const Text('Desbloquear'),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }
}
