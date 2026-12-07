import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/verification.dart';

/// Verificações de identidade enviadas pelos guias: a equipe compara o
/// documento com a selfie e aprova ou recusa. As fotos são apagadas na
/// decisão.
class VerificationsSection extends StatelessWidget {
  const VerificationsSection({super.key});

  Future<void> _decide(
    BuildContext context,
    String uid,
    String name, {
    required bool approve,
  }) async {
    var note = '';
    if (!approve) {
      final controller = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Recusar verificação de $name'),
          content: TextField(
            controller: controller,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'Motivo (o guia vê)',
              hintText: 'Ex.: documento ilegível, rosto não aparece.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Recusar'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      note = controller.text;
    }
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Verification.decide(uid: uid, approve: approve, note: note);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? '$name verificado. As fotos foram apagadas.'
                : 'Verificação recusada. As fotos foram apagadas.',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível salvar. Confira se as regras novas foram '
            'publicadas.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('verifications')
              .where('status', isEqualTo: 'enviado')
              .limit(50)
              .snapshots(),
          builder: (context, snap) {
            final docs = snap.data?.docs ?? const [];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Verificação de identidade',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  docs.isEmpty
                      ? 'Nenhuma verificação aguardando.'
                      : '${docs.length} ${docs.length == 1 ? 'guia aguarda' : 'guias aguardam'}. '
                            'Confira se o rosto da selfie é o do documento e se '
                            'o nome bate com o cadastro.',
                ),
                if (snap.hasError)
                  const Text('Não foi possível carregar as verificações.'),
                for (final d in docs) ...[
                  const Divider(),
                  Text(
                    d.data()['name'] as String? ?? 'Guia',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final kind in Verification.kinds)
                        _Photo(uid: d.id, kind: kind),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _decide(
                          context,
                          d.id,
                          d.data()['name'] as String? ?? 'Guia',
                          approve: true,
                        ),
                        icon: const Icon(Icons.verified_rounded),
                        label: const Text('Aprovar e dar o selo'),
                      ),
                      OutlinedButton(
                        onPressed: () => _decide(
                          context,
                          d.id,
                          d.data()['name'] as String? ?? 'Guia',
                          approve: false,
                        ),
                        child: const Text('Recusar'),
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.uid, required this.kind});

  final String uid;
  final String kind;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: Verification.image(uid, kind).get(),
      builder: (context, snap) {
        final blob = snap.data?.data()?['image'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(kind == 'selfie' ? 'Selfie' : 'Documento'),
            const SizedBox(height: 4),
            SizedBox(
              width: 320,
              height: 220,
              child: blob is Blob
                  ? InteractiveViewer(
                      child: Image.memory(blob.bytes, fit: BoxFit.contain),
                    )
                  : Center(
                      child: snap.connectionState == ConnectionState.done
                          ? const Text('Foto não encontrada.')
                          : const CircularProgressIndicator(),
                    ),
            ),
          ],
        );
      },
    );
  }
}
