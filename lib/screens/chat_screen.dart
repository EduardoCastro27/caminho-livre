import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/guide_service.dart';
import '../services/safety.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/moderation_widgets.dart';

/// Mensagem do chat de um pedido (`guideRequests/{id}/messages`).
class ChatMessage {
  const ChatMessage({
    required this.from,
    required this.text,
    this.at,
    this.flags = const [],
  });

  final String from;
  final String text;
  final DateTime? at;
  final List<SafetyFlag> flags;

  static ChatMessage fromMap(Map<String, dynamic> data) => ChatMessage(
    from: data['from'] as String? ?? '',
    text: data['text'] as String? ?? '',
    at: (data['at'] as Timestamp?)?.toDate(),
    flags: (data['flags'] as List<dynamic>? ?? [])
        .map((f) => SafetyFlag.byName(f as String?))
        .whereType<SafetyFlag>()
        .toList(),
  );
}

/// Chat interno entre quem pediu e o guia. Funciona enquanto o pedido está
/// aberto; telefone só aparece depois do encontro confirmado. Mensagens que
/// falam de dinheiro, senhas, links ou contatos fora do app são destacadas.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.request, this.secret});

  final GuideRequest request;

  /// Código do encontro (só no aparelho de quem pediu): não pode ir pelo chat.
  final String? secret;

  static Future<void> open(
    BuildContext context,
    GuideRequest request, {
    String? secret,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ChatScreen(request: request, secret: secret),
    ),
  );

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  var _sending = false;

  late final _messages = widget.request.reference!
      .collection('messages')
      .orderBy('at')
      .limitToLast(200)
      .snapshots();
  late final _doc = widget.request.reference!.snapshots();

  String get _uid => AppState.instance.user!.uid;

  bool get _isGuide => widget.request.guideId == _uid;

  String get _other =>
      _isGuide ? widget.request.requesterName : widget.request.guideName;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(GuideRequest r) async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    final secret = widget.secret;
    if (secret != null && text.contains(secret)) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Não envie o código pelo chat'),
          content: const Text(
            'O código do encontro serve para confirmar que o guia está com '
            'você. Diga o código pessoalmente, quando se encontrarem.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Entendi'),
            ),
          ],
        ),
      );
      return;
    }
    final flags = SafetyFilter.check(text, beforeStart: !r.inProgress);
    if (flags.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.shield_rounded),
          title: const Text('Confira antes de enviar'),
          content: Text(
            '${SafetyFilter.describe(flags)} No Caminho Livre ninguém paga '
            'nada, e dados de banco, senhas e códigos nunca devem ser '
            'passados. A mensagem fica destacada para $_other e pode ser '
            'revista pela equipe.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Editar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Enviar mesmo assim'),
            ),
          ],
        ),
      );
      if (go != true) return;
    }
    setState(() => _sending = true);
    try {
      await widget.request.reference!.collection('messages').add({
        'from': _uid,
        'text': text,
        'at': FieldValue.serverTimestamp(),
        'flags': [for (final f in flags) f.name],
      });
      _text.clear();
    } catch (_) {
      AppState.instance.announce(
        'Não foi possível enviar a mensagem.',
        assistive: !_isGuide,
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('Conversa com $_other'),
        actions: [
          const ContrastButton(),
          SafetyMenuButton(
            targetId: _isGuide
                ? widget.request.requesterId
                : widget.request.guideId,
            targetName: _other,
            where: 'chat',
            requestId: widget.request.id,
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _doc,
        builder: (context, docSnap) {
          final r = docSnap.hasData && docSnap.data!.exists
              ? GuideRequest.fromDoc(docSnap.data!)
              : widget.request;
          return Column(
            children: [
              Material(
                color: scheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.shield_rounded,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'O Caminho Livre não tem pagamento. Nunca envie '
                          'dinheiro, Pix, senhas ou códigos do banco.',
                          style: TextStyle(
                            color: scheme.onSecondaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: _messages,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Não foi possível abrir a conversa.'),
                        ),
                      );
                    }
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final list = snap.data!.docs
                        .map((d) => ChatMessage.fromMap(d.data()))
                        .toList()
                        .reversed
                        .toList();
                    if (list.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Combine aqui os detalhes do encontro com $_other.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      );
                    }
                    return ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.all(12),
                      itemCount: list.length,
                      itemBuilder: (context, i) => _Bubble(
                        message: list[i],
                        mine: list[i].from == _uid,
                        otherName: _other,
                      ),
                    );
                  },
                ),
              ),
              if (r.open)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _text,
                            minLines: 1,
                            maxLines: 4,
                            maxLength: 500,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Mensagem',
                              counterText: '',
                            ),
                            onSubmitted: (_) => _send(r),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          tooltip: 'Enviar mensagem',
                          iconSize: 28,
                          onPressed: _sending ? null : () => _send(r),
                          icon: const Icon(Icons.send_rounded),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Este pedido foi ${r.statusLabel.toLowerCase()}. A '
                      'conversa fica só para consulta.',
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

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.mine,
    required this.otherName,
  });

  final ChatMessage message;
  final bool mine;
  final String otherName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final warn = message.flags.isNotEmpty;
    final at = message.at;
    final time = at == null
        ? 'enviando'
        : '${at.hour.toString().padLeft(2, '0')}:'
              '${at.minute.toString().padLeft(2, '0')}';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Semantics(
          label:
              '${mine ? 'Você' : otherName}, $time: ${message.text}'
              '${warn && !mine ? '. Atenção: ${SafetyFilter.describe(message.flags)}' : ''}',
          excludeSemantics: true,
          child: Card(
            color: mine ? scheme.primaryContainer : null,
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (warn && !mine)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Atenção: ${SafetyFilter.describe(message.flags)} '
                        'Não envie dinheiro, senhas ou códigos. Na dúvida, '
                        'encerre e denuncie.',
                        style: TextStyle(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  Text(message.text, style: const TextStyle(fontSize: 16)),
                  const SizedBox(height: 4),
                  Text(time, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
